use crate::service::http::{
    is_local_host, parse_query_params, HttpRequest, HttpResponse, STATUS_BAD_REQUEST,
    STATUS_CONFLICT, STATUS_FORBIDDEN, STATUS_INTERNAL_SERVER_ERROR, STATUS_LENGTH_REQUIRED,
    STATUS_METHOD_NOT_ALLOWED, STATUS_NOT_FOUND, STATUS_OK, STATUS_PAYLOAD_TOO_LARGE,
};
use fc_types::helper_rpc::{
    CoreKernel, ErrorDetails, ErrorResponse, PingParams, StartParams, StartResponse, StopParams,
    StopResponse,
};
use once_cell::sync::Lazy;
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::collections::VecDeque;
use std::fs::{File, OpenOptions};
#[cfg(all(
    not(all(feature = "windows-service", target_os = "windows")),
    not(target_os = "linux")
))]
use std::future::pending;
#[cfg(not(any(
    all(feature = "windows-service", target_os = "windows"),
    target_os = "linux"
)))]
use std::future::Future;
use std::io::{BufRead, Error, Read, Write};
#[cfg(windows)]
use std::os::windows::fs::OpenOptionsExt;
#[cfg(windows)]
use std::os::windows::io::AsRawHandle;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Mutex, MutexGuard};
use std::time::{Duration, Instant};
use std::{io, thread};
#[cfg(windows)]
use windows_sys::Win32::Foundation::{CloseHandle, HANDLE};
#[cfg(windows)]
use windows_sys::Win32::Storage::FileSystem::FILE_SHARE_READ;
#[cfg(windows)]
use windows_sys::Win32::System::JobObjects::{
    AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation,
    SetInformationJobObject, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
    JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
};

#[cfg(not(any(
    all(feature = "windows-service", target_os = "windows"),
    target_os = "linux"
)))]
const LISTEN_PORT: u16 = 47890;
#[cfg(not(target_os = "linux"))]
const CORE_PIPE_PREFIX: &str = r"\\.\pipe\FlClashCore_";
#[cfg(target_os = "linux")]
const CORE_SOCKET_PREFIX: &str = "/tmp/FlClashSocket_";
#[cfg(target_os = "linux")]
const CORE_SOCKET_SUFFIX: &str = ".sock";
const PROTOCOL_VERSION_HEADER: &str = "x-flclash-helper-protocol";
#[cfg(windows)]
const PROTOCOL_VERSION: &str = "9";
#[cfg(not(windows))]
const PROTOCOL_VERSION: &str = "7";
const EXPECTED_CORE_SHA256: &str = env!("CORE_SHA256");
const EXPECTED_CONCORD_CORE_SHA256: &str = env!("CONCORD_CORE_SHA256");
const EXPECTED_CONCORD_TSNET_SHA256: &str = env!("CONCORD_TSNET_SHA256");
const LOG_CAPACITY: usize = 100;
pub(super) const MAX_REQUEST_BODY_BYTES: u64 = 4096;
const CORE_EXIT_TIMEOUT: Duration = Duration::from_millis(1500);
const CORE_GRACEFUL_EXIT_TIMEOUT: Duration = Duration::from_millis(3000);
const CORE_EXIT_POLL_INTERVAL: Duration = Duration::from_millis(20);

struct ManagedCore {
    session_id: String,
    child: Child,
    #[cfg(windows)]
    _job: CoreJob,
}

impl ManagedCore {
    fn adopt(session_id: String, child: Child) -> Result<Self, (Error, Child)> {
        #[cfg(windows)]
        let job = match CoreJob::bind(&child) {
            Ok(job) => job,
            Err(error) => return Err((error, child)),
        };
        Ok(Self {
            session_id,
            child,
            #[cfg(windows)]
            _job: job,
        })
    }

    fn terminate(&mut self) -> Result<(), Error> {
        if self.request_exit() && self.wait_for_exit(CORE_GRACEFUL_EXIT_TIMEOUT)? {
            return Ok(());
        }
        let _ = self.child.kill();
        if self.wait_for_exit(CORE_EXIT_TIMEOUT)? {
            return Ok(());
        }
        Err(Error::other("Core did not exit after termination"))
    }

    fn wait_for_exit(&mut self, timeout: Duration) -> Result<bool, Error> {
        let deadline = Instant::now() + timeout;
        loop {
            if self.child.try_wait()?.is_some() {
                return Ok(true);
            }
            if Instant::now() >= deadline {
                return Ok(false);
            }
            thread::sleep(CORE_EXIT_POLL_INTERVAL);
        }
    }

    /// Only the TUN device dies with the process; SIGTERM lets the Core remove
    /// the policy routes sing-tun installed for it.
    #[cfg(target_os = "linux")]
    fn request_exit(&mut self) -> bool {
        // SAFETY: the child is unreaped, so its pid cannot have been recycled.
        unsafe { libc::kill(self.child.id() as libc::pid_t, libc::SIGTERM) == 0 }
    }

    #[cfg(not(target_os = "linux"))]
    fn request_exit(&mut self) -> bool {
        false
    }
}

/// Windows has no cgroup to take the Core down with a crashed Helper, so the
/// Core lives in a job that the kernel kills when the Helper's handle closes.
#[cfg(windows)]
struct CoreJob(HANDLE);

#[cfg(windows)]
impl CoreJob {
    fn bind(child: &Child) -> Result<Self, Error> {
        // SAFETY: plain kernel32 calls on handles this process owns; the job
        // handle is closed by Drop and the process handle stays with `child`.
        unsafe {
            let job = CreateJobObjectW(std::ptr::null(), std::ptr::null());
            if job == 0 {
                return Err(Error::last_os_error());
            }
            let job = Self(job);
            let mut limits: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
            limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            if SetInformationJobObject(
                job.0,
                JobObjectExtendedLimitInformation,
                &limits as *const _ as *const _,
                std::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
            ) == 0
            {
                return Err(Error::last_os_error());
            }
            if AssignProcessToJobObject(job.0, child.as_raw_handle() as HANDLE) == 0 {
                return Err(Error::last_os_error());
            }
            Ok(job)
        }
    }
}

#[cfg(windows)]
impl Drop for CoreJob {
    fn drop(&mut self) {
        // SAFETY: the handle came from CreateJobObjectW and is closed once.
        unsafe {
            CloseHandle(self.0);
        }
    }
}

struct VerifiedCore {
    path: PathBuf,
    directory: PathBuf,
    _handle: File,
    _tsnet_handle: Option<File>,
}

impl VerifiedCore {
    fn open(kernel: CoreKernel) -> Result<Self, Error> {
        match kernel {
            CoreKernel::Mihomo => {
                let path = core_path()?;
                let directory = path
                    .parent()
                    .ok_or_else(|| Error::other("Core executable has no parent directory"))?
                    .to_path_buf();
                let handle = open_verified_core(&path, EXPECTED_CORE_SHA256)?;
                Ok(Self {
                    path,
                    directory,
                    _handle: handle,
                    _tsnet_handle: None,
                })
            }
            CoreKernel::Concord => {
                let path = concord_core_path()?;
                let tsnet_path = concord_tsnet_path()?;
                let directory = path
                    .parent()
                    .ok_or_else(|| Error::other("Core executable has no parent directory"))?
                    .to_path_buf();
                let (handle, tsnet_handle) = open_verified_concord(
                    &path,
                    &tsnet_path,
                    EXPECTED_CONCORD_CORE_SHA256,
                    EXPECTED_CONCORD_TSNET_SHA256,
                )?;
                Ok(Self {
                    path,
                    directory,
                    _handle: handle,
                    _tsnet_handle: Some(tsnet_handle),
                })
            }
        }
    }

    fn spawn(
        &self,
        kernel: CoreKernel,
        address: &str,
        token: Option<&str>,
    ) -> Result<Child, Error> {
        let mut command = Command::new(&self.path);
        command
            .current_dir(&self.directory)
            .stderr(Stdio::piped())
            .arg(address);
        if kernel == CoreKernel::Concord {
            command.stdin(Stdio::piped());
            #[cfg(all(feature = "windows-service", target_os = "windows"))]
            if let Some(sid) = super::windows::owner_sid() {
                command.env("CONCORD_HOME_OWNER_SID", sid);
            }
        }
        #[cfg(target_os = "linux")]
        adopt_core_owner(&mut command)?;
        let mut child = command.spawn()?;
        if kernel == CoreKernel::Concord {
            let Some(token) = token else {
                let _ = child.kill();
                let _ = child.wait();
                return Err(Error::other("Concord session token is missing"));
            };
            if let Some(mut stdin) = child.stdin.take() {
                if let Err(error) = writeln!(stdin, "{token}").and_then(|()| stdin.flush()) {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err(error);
                }
            } else {
                let _ = child.kill();
                let _ = child.wait();
                return Err(Error::other("Concord stdin pipe was not created"));
            }
        }
        Ok(child)
    }
}

/// The Core hands files back to its real UID only when that differs from its
/// effective one, so the child needs a setuid Core's split credentials.
#[cfg(target_os = "linux")]
fn adopt_core_owner(command: &mut Command) -> Result<(), Error> {
    use std::os::unix::process::CommandExt;

    let (uid, gid) = super::linux::core_owner()?;
    // SAFETY: async-signal-safe calls touching only this child, before exec.
    unsafe {
        command.pre_exec(move || {
            if libc::setresgid(gid, 0, 0) != 0 || libc::setresuid(uid, 0, 0) != 0 {
                return Err(Error::last_os_error());
            }
            Ok(())
        });
    }
    Ok(())
}

#[derive(Debug, PartialEq, Eq)]
enum StopDecision {
    NotRunning,
    Stop,
    SessionMismatch,
}

fn core_path() -> Result<PathBuf, Error> {
    let helper_path = std::env::current_exe()?;
    let directory = helper_path
        .parent()
        .ok_or_else(|| Error::other("helper executable has no parent directory"))?;
    Ok(directory.join(env!("CORE_NAME")))
}

fn concord_core_path() -> Result<PathBuf, Error> {
    let helper_path = std::env::current_exe()?;
    let directory = helper_path
        .parent()
        .ok_or_else(|| Error::other("helper executable has no parent directory"))?;
    Ok(directory.join(env!("CONCORD_CORE_NAME")))
}

fn concord_tsnet_path() -> Result<PathBuf, Error> {
    let helper_path = std::env::current_exe()?;
    let directory = helper_path
        .parent()
        .ok_or_else(|| Error::other("helper executable has no parent directory"))?;
    Ok(directory.join(env!("CONCORD_TSNET_NAME")))
}

fn open_core(path: &Path) -> Result<File, Error> {
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(windows)]
    options.share_mode(FILE_SHARE_READ);
    options.open(path)
}

fn sha256_file(file: &mut File) -> Result<String, Error> {
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; 256 * 1024];

    loop {
        let bytes_read = file.read(&mut buffer)?;
        if bytes_read == 0 {
            break;
        }
        hasher.update(&buffer[..bytes_read]);
    }

    Ok(format!("{:x}", hasher.finalize()))
}

fn open_verified_core(path: &Path, expected_sha256: &str) -> Result<File, Error> {
    if expected_sha256.is_empty() {
        return Err(Error::other("expected Core SHA256 is empty"));
    }
    let mut core_file = open_core(path)?;
    if sha256_file(&mut core_file)? != expected_sha256 {
        return Err(Error::other("Core executable SHA256 mismatch"));
    }
    Ok(core_file)
}

fn open_verified_concord(
    core_path: &Path,
    tsnet_path: &Path,
    expected_core_sha256: &str,
    expected_tsnet_sha256: &str,
) -> Result<(File, File), Error> {
    let core_file = open_verified_core(core_path, expected_core_sha256)?;
    let tsnet_file = open_verified_core(tsnet_path, expected_tsnet_sha256)?;
    Ok((core_file, tsnet_file))
}

#[cfg(not(target_os = "linux"))]
fn is_allowed_core_address(address: &str) -> bool {
    let Some(suffix) = address.strip_prefix(CORE_PIPE_PREFIX) else {
        return false;
    };
    is_valid_session_id(suffix)
}

#[cfg(target_os = "linux")]
fn is_allowed_core_address(address: &str) -> bool {
    let Some(suffix) = address.strip_prefix(CORE_SOCKET_PREFIX) else {
        return false;
    };
    let Some(digits) = suffix.strip_suffix(CORE_SOCKET_SUFFIX) else {
        return false;
    };
    !digits.is_empty() && digits.len() <= 10 && digits.bytes().all(|byte| byte.is_ascii_digit())
}

fn is_valid_session_id(value: &str) -> bool {
    value.len() == 32
        && value
            .bytes()
            .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte))
}

fn stop_decision(current: Option<&str>, requested: &str) -> StopDecision {
    match current {
        None => StopDecision::NotRunning,
        Some(session_id) if session_id == requested => StopDecision::Stop,
        Some(_) => StopDecision::SessionMismatch,
    }
}

static LOGS: Lazy<Mutex<VecDeque<String>>> =
    Lazy::new(|| Mutex::new(VecDeque::with_capacity(LOG_CAPACITY)));
static MANAGED_CORE: Lazy<Mutex<Option<ManagedCore>>> = Lazy::new(|| Mutex::new(None));

fn lock_surviving_poison<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// A Core whose app went away exits on its own, and stays a zombie until it is
/// waited on; without this nothing waits before the next start or stop.
fn reap_exited_core(session_id: &str) {
    let deadline = Instant::now() + CORE_EXIT_TIMEOUT;
    loop {
        {
            let mut managed = lock_surviving_poison(&MANAGED_CORE);
            let Some(core) = managed
                .as_mut()
                .filter(|core| core.session_id == session_id)
            else {
                return;
            };
            match core.child.try_wait() {
                Ok(Some(status)) => {
                    log_message(format!("Core exited on its own: {status}"));
                    *managed = None;
                    return;
                }
                Ok(None) => {}
                Err(_) => return,
            }
        }
        if Instant::now() >= deadline {
            return;
        }
        thread::sleep(CORE_EXIT_POLL_INTERVAL);
    }
}

fn release_managed_core(managed: &mut Option<ManagedCore>) -> Result<(), Error> {
    let Some(core) = managed.as_mut() else {
        return Ok(());
    };
    core.terminate()?;
    *managed = None;
    Ok(())
}

fn json_response<T: Serialize>(value: &T, status: u16) -> HttpResponse {
    match serde_json::to_vec(value) {
        Ok(body) => HttpResponse::new(status, body).with_header("Content-Type", "application/json"),
        Err(error) => HttpResponse::text(
            STATUS_INTERNAL_SERVER_ERROR,
            format!("failed to encode response: {error}"),
        )
        .with_header("Content-Type", "text/plain; charset=utf-8"),
    }
}

fn error_response(code: &'static str, message: impl Into<String>, status: u16) -> HttpResponse {
    json_response(
        &ErrorResponse {
            code: code.to_string(),
            message: message.into(),
            details: None,
        },
        status,
    )
}

/// The OS error code is what lets the app tell a Core that Windows refused on
/// policy grounds (Smart App Control, AppLocker) from one that is broken.
fn launch_failure_response(error: &Error) -> HttpResponse {
    json_response(
        &ErrorResponse {
            code: "processLaunchFailed".to_string(),
            message: error.to_string(),
            details: error
                .raw_os_error()
                .map(|os_error| ErrorDetails { os_error }),
        },
        STATUS_INTERNAL_SERVER_ERROR,
    )
}

fn start(start_params: StartParams) -> HttpResponse {
    if !is_allowed_core_address(&start_params.address) {
        return error_response("invalidRequest", "invalid Core address", STATUS_BAD_REQUEST);
    }
    if !is_valid_session_id(&start_params.session_id) {
        return error_response(
            "invalidRequest",
            "invalid Core session ID",
            STATUS_BAD_REQUEST,
        );
    }
    if start_params.kernel == CoreKernel::Concord
        && !start_params
            .token
            .as_deref()
            .is_some_and(is_valid_session_id)
    {
        return error_response(
            "invalidRequest",
            "invalid Concord session token",
            STATUS_BAD_REQUEST,
        );
    }
    #[cfg(target_os = "linux")]
    if let Err(error) = super::linux::ensure_owner_socket(&start_params.address) {
        return error_response("invalidRequest", error.to_string(), STATUS_BAD_REQUEST);
    }
    launch(start_params)
}

/// Releases the managed Core before anything else, so a request reaching this
/// point must already be accepted: a rejected one has to leave it running.
fn launch(start_params: StartParams) -> HttpResponse {
    let mut managed = lock_surviving_poison(&MANAGED_CORE);
    if let Err(error) = release_managed_core(&mut managed) {
        log_message(format!(
            "Helper could not release the managed Core: {error}"
        ));
        return error_response(
            "coreStopFailed",
            error.to_string(),
            STATUS_INTERNAL_SERVER_ERROR,
        );
    }
    let core = match VerifiedCore::open(start_params.kernel) {
        Ok(core) => core,
        Err(error) => {
            return error_response("coreVerificationFailed", error.to_string(), STATUS_CONFLICT)
        }
    };

    match core.spawn(
        start_params.kernel,
        &start_params.address,
        start_params.token.as_deref(),
    ) {
        Ok(mut child) => {
            let process_id = child.id();
            if let Some(stderr) = child.stderr.take() {
                let reader = io::BufReader::new(stderr);
                let session_id = start_params.session_id.clone();
                thread::spawn(move || {
                    for line in reader.lines() {
                        match line {
                            Ok(output) => {
                                log_message(output);
                            }
                            Err(_) => {
                                break;
                            }
                        }
                    }
                    reap_exited_core(&session_id);
                });
            }
            *managed = match ManagedCore::adopt(start_params.session_id.clone(), child) {
                Ok(core) => Some(core),
                Err((error, mut child)) => {
                    let _ = child.kill();
                    let _ = child.wait();
                    log_message(format!("Helper could not confine the Core: {error}"));
                    return error_response(
                        "internalError",
                        format!("Core confinement failed: {error}"),
                        STATUS_INTERNAL_SERVER_ERROR,
                    );
                }
            };
            json_response(
                &StartResponse {
                    session_id: start_params.session_id,
                    pid: process_id,
                },
                STATUS_OK,
            )
        }
        Err(e) => {
            log_message(e.to_string());
            launch_failure_response(&e)
        }
    }
}

fn stop_core(stop_params: StopParams) -> HttpResponse {
    if !is_valid_session_id(&stop_params.session_id) {
        return error_response(
            "invalidRequest",
            "invalid Core session ID",
            STATUS_BAD_REQUEST,
        );
    }
    let mut managed = lock_surviving_poison(&MANAGED_CORE);
    match stop_decision(
        managed.as_ref().map(|core| core.session_id.as_str()),
        &stop_params.session_id,
    ) {
        StopDecision::NotRunning => json_response(
            &StopResponse {
                session_id: stop_params.session_id,
                stopped: false,
                reason: Some("notRunning".to_string()),
            },
            STATUS_OK,
        ),
        StopDecision::SessionMismatch => json_response(
            &StopResponse {
                session_id: stop_params.session_id,
                stopped: false,
                reason: Some("sessionMismatch".to_string()),
            },
            STATUS_CONFLICT,
        ),
        StopDecision::Stop => match release_managed_core(&mut managed) {
            Ok(()) => json_response(
                &StopResponse {
                    session_id: stop_params.session_id,
                    stopped: true,
                    reason: None,
                },
                STATUS_OK,
            ),
            Err(error) => {
                log_message(format!("Helper could not stop the managed Core: {error}"));
                error_response(
                    "coreStopFailed",
                    error.to_string(),
                    STATUS_INTERNAL_SERVER_ERROR,
                )
            }
        },
    }
}

pub(super) fn log_message(message: String) {
    let mut log_buffer = lock_surviving_poison(&LOGS);
    while log_buffer.len() >= LOG_CAPACITY {
        log_buffer.pop_front();
    }
    log_buffer.push_back(message);
}

fn get_logs() -> HttpResponse {
    let log_buffer = lock_surviving_poison(&LOGS);
    let capacity = log_buffer
        .iter()
        .map(String::len)
        .sum::<usize>()
        .saturating_add(log_buffer.len());
    let mut value = String::with_capacity(capacity);
    for (idx, line) in log_buffer.iter().enumerate() {
        if idx > 0 {
            value.push('\n');
        }
        value.push_str(line);
    }
    HttpResponse::text(STATUS_OK, value)
        .with_header("Content-Type", "text/plain; charset=utf-8")
        .with_header("Cache-Control", "no-store")
}

fn ping_response(result: Result<PathBuf, Error>) -> HttpResponse {
    let (value, status) = match result {
        Ok(path) => (path.to_string_lossy().into_owned(), STATUS_OK),
        Err(error) => (error.to_string(), STATUS_CONFLICT),
    };
    HttpResponse::text(status, value).with_header(PROTOCOL_VERSION_HEADER, PROTOCOL_VERSION)
}

fn ping_core_sha256_mismatch() -> HttpResponse {
    error_response(
        "coreSha256Mismatch",
        "Core SHA256 mismatch",
        STATUS_CONFLICT,
    )
    .with_header(PROTOCOL_VERSION_HEADER, PROTOCOL_VERSION)
}

fn probe_helper_path(kernel: CoreKernel) -> Result<PathBuf, Error> {
    match kernel {
        CoreKernel::Mihomo => {
            open_core(&core_path()?)?;
        }
        CoreKernel::Concord => {
            open_core(&concord_core_path()?)?;
            open_core(&concord_tsnet_path()?)?;
        }
    }
    std::env::current_exe()
}

fn ping(ping_params: PingParams) -> HttpResponse {
    let (expected, missing_companion, tsnet_mismatch) = match ping_params.kernel {
        CoreKernel::Mihomo => (EXPECTED_CORE_SHA256, false, false),
        CoreKernel::Concord => (
            EXPECTED_CONCORD_CORE_SHA256,
            EXPECTED_CONCORD_TSNET_SHA256.is_empty(),
            ping_params
                .tsnet_sha256
                .as_deref()
                .is_some_and(|sha| sha != EXPECTED_CONCORD_TSNET_SHA256),
        ),
    };
    if expected.is_empty()
        || missing_companion
        || tsnet_mismatch
        || ping_params.core_sha256 != expected
    {
        log_message("Helper ping rejected a Core SHA256 mismatch".to_string());
        return ping_core_sha256_mismatch();
    }

    let result = probe_helper_path(ping_params.kernel);
    if let Err(error) = &result {
        log_message(format!("Helper ping failed: {error}"));
    }
    ping_response(result)
}

fn parse_ping_params(query: Option<&str>) -> Option<PingParams> {
    let params = parse_query_params(query)?;
    match params.as_slice() {
        [(key, sha)] if key == "coreSha256" => Some(PingParams {
            kernel: CoreKernel::Mihomo,
            core_sha256: sha.clone(),
            tsnet_sha256: None,
        }),
        [(key, sha)] if key == "concordSha256" => Some(PingParams {
            kernel: CoreKernel::Concord,
            core_sha256: sha.clone(),
            tsnet_sha256: None,
        }),
        _ if params.len() == 2 => {
            let concord_sha = params
                .iter()
                .find(|(k, _)| k == "concordSha256")
                .map(|(_, v)| v.clone())?;
            let tsnet_sha = params
                .iter()
                .find(|(k, _)| k == "concordTsnetSha256")
                .map(|(_, v)| v.clone())?;
            Some(PingParams {
                kernel: CoreKernel::Concord,
                core_sha256: concord_sha,
                tsnet_sha256: Some(tsnet_sha),
            })
        }
        _ => None,
    }
}

fn validate_post_body(req: &HttpRequest) -> Result<(), HttpResponse> {
    if req.chunked || req.content_length.is_none() {
        return Err(error_response(
            "invalidRequest",
            "request body length is required",
            STATUS_LENGTH_REQUIRED,
        ));
    }
    if req.content_length.unwrap_or(0) > MAX_REQUEST_BODY_BYTES {
        return Err(error_response(
            "invalidRequest",
            "request body exceeds 4096 bytes",
            STATUS_PAYLOAD_TOO_LARGE,
        )
        .with_header("connection", "close"));
    }
    Ok(())
}

pub(super) async fn handle_request(req: HttpRequest) -> HttpResponse {
    let local_host = req.header("host").is_none_or(is_local_host);
    if req.header("origin").is_some() || !local_host {
        return error_response(
            "invalidRequest",
            "browser origins and non-local hosts are not allowed",
            STATUS_FORBIDDEN,
        )
        .with_header("connection", "close");
    }

    match req.path.as_str() {
        "/ping" => {
            if req.method != "GET" {
                return error_response(
                    "invalidRequest",
                    "Helper endpoint does not accept this method",
                    STATUS_METHOD_NOT_ALLOWED,
                );
            }
            let Some(ping_params) = parse_ping_params(req.query.as_deref()) else {
                return error_response("invalidRequest", "invalid ping query", STATUS_BAD_REQUEST)
                    .with_header(PROTOCOL_VERSION_HEADER, PROTOCOL_VERSION);
            };
            tokio::task::spawn_blocking(move || ping(ping_params))
                .await
                .unwrap_or_else(|error| {
                    ping_response(Err(Error::other(format!(
                        "Helper ping task failed: {error}"
                    ))))
                })
        }
        "/start" => {
            if req.method != "POST" {
                return error_response(
                    "invalidRequest",
                    "Helper endpoint does not accept this method",
                    STATUS_METHOD_NOT_ALLOWED,
                );
            }
            if let Err(response) = validate_post_body(&req) {
                return response;
            }
            let Ok(start_params) = serde_json::from_slice::<StartParams>(&req.body) else {
                return error_response(
                    "invalidRequest",
                    "invalid JSON request body",
                    STATUS_BAD_REQUEST,
                );
            };
            match tokio::task::spawn_blocking(move || start(start_params)).await {
                Ok(response) => response,
                Err(error) => error_response(
                    "internalError",
                    format!("Core start task failed: {error}"),
                    STATUS_INTERNAL_SERVER_ERROR,
                ),
            }
        }
        "/stop" => {
            if req.method != "POST" {
                return error_response(
                    "invalidRequest",
                    "Helper endpoint does not accept this method",
                    STATUS_METHOD_NOT_ALLOWED,
                );
            }
            if let Err(response) = validate_post_body(&req) {
                return response;
            }
            let Ok(stop_params) = serde_json::from_slice::<StopParams>(&req.body) else {
                return error_response(
                    "invalidRequest",
                    "invalid JSON request body",
                    STATUS_BAD_REQUEST,
                );
            };
            match tokio::task::spawn_blocking(move || stop_core(stop_params)).await {
                Ok(response) => response,
                Err(error) => error_response(
                    "internalError",
                    format!("Core stop task failed: {error}"),
                    STATUS_INTERNAL_SERVER_ERROR,
                ),
            }
        }
        "/logs" => {
            if req.method != "GET" {
                return error_response(
                    "invalidRequest",
                    "Helper endpoint does not accept this method",
                    STATUS_METHOD_NOT_ALLOWED,
                );
            }
            get_logs()
        }
        _ => error_response("notFound", "Helper endpoint not found", STATUS_NOT_FOUND),
    }
}

pub(super) fn ensure_core_sha256_configured() -> anyhow::Result<()> {
    if EXPECTED_CORE_SHA256.is_empty() {
        anyhow::bail!("expected Core SHA256 is empty");
    }
    Ok(())
}

pub(super) fn release_managed_core_on_shutdown() {
    let mut managed = lock_surviving_poison(&MANAGED_CORE);
    if let Err(error) = release_managed_core(&mut managed) {
        log_message(format!(
            "Helper could not stop the managed Core on shutdown: {error}"
        ));
    }
}

#[cfg(all(
    not(all(feature = "windows-service", target_os = "windows")),
    not(target_os = "linux")
))]
pub async fn run_service() -> anyhow::Result<()> {
    run_service_until(pending(), || Ok(())).await
}

#[cfg(not(any(
    all(feature = "windows-service", target_os = "windows"),
    target_os = "linux"
)))]
async fn run_service_until<F, S>(shutdown: F, on_started: S) -> anyhow::Result<()>
where
    F: Future<Output = ()> + Send + 'static,
    S: FnOnce() -> anyhow::Result<()>,
{
    ensure_core_sha256_configured()?;

    let listener = tokio::net::TcpListener::bind((std::net::Ipv4Addr::LOCALHOST, LISTEN_PORT))
        .await
        .map_err(|error| anyhow::anyhow!("bind helper server: {error}"))?;
    on_started()?;
    tokio::pin!(shutdown);
    loop {
        tokio::select! {
            _ = &mut shutdown => break,
            accepted = listener.accept() => {
                match accepted {
                    Ok((stream, _)) => {
                        tokio::spawn(crate::service::http::serve_stream(
                            stream,
                            MAX_REQUEST_BODY_BYTES,
                            handle_request,
                        ));
                    }
                    Err(error) => {
                        log_message(format!("Helper could not accept a connection: {error}"));
                        tokio::time::sleep(Duration::from_secs(1)).await;
                    }
                }
            }
        }
    }
    release_managed_core_on_shutdown();

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    static PROCESS_STATE: Mutex<()> = Mutex::new(());

    fn lock_process_state() -> std::sync::MutexGuard<'static, ()> {
        PROCESS_STATE
            .lock()
            .unwrap_or_else(|error| error.into_inner())
    }

    #[cfg(not(target_os = "linux"))]
    const ALLOWED_CORE_ADDRESS: &str = r"\\.\pipe\FlClashCore_0123456789abcdef0123456789abcdef";
    #[cfg(target_os = "linux")]
    const ALLOWED_CORE_ADDRESS: &str = "/tmp/FlClashSocket_4821.sock";

    fn spawn_placeholder_core() -> Child {
        #[cfg(windows)]
        let mut command = {
            let mut command = Command::new("cmd");
            command.args(["/c", "exit"]);
            command
        };
        #[cfg(not(windows))]
        let mut command = Command::new("true");
        command
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .expect("spawn placeholder Core")
    }

    fn spawn_running_core() -> Child {
        #[cfg(windows)]
        let mut command = {
            let mut command = Command::new("ping");
            command.args(["-n", "60", "127.0.0.1"]);
            command
        };
        #[cfg(not(windows))]
        let mut command = {
            let mut command = Command::new("sleep");
            command.arg("60");
            command
        };
        command
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .expect("spawn running Core")
    }

    fn adopt_core(session_id: &str) {
        *lock_surviving_poison(&MANAGED_CORE) =
            Some(ManagedCore::adopt(session_id.to_string(), spawn_running_core()).unwrap());
    }

    #[test]
    fn protocol_uses_lowercase_session_ownership() {
        assert_eq!(PROTOCOL_VERSION, if cfg!(windows) { "9" } else { "7" });
        assert!(is_valid_session_id("0123456789abcdef0123456789abcdef"));
        assert!(!is_valid_session_id("ABCDEF0123456789abcdef0123456789"));
        assert!(!is_valid_session_id("0123456789abcdef"));
    }

    #[test]
    fn stop_decision_never_touches_another_session() {
        let requested = "0123456789abcdef0123456789abcdef";
        let other = "fedcba9876543210fedcba9876543210";

        assert_eq!(stop_decision(None, requested), StopDecision::NotRunning);
        assert_eq!(
            stop_decision(Some(requested), requested),
            StopDecision::Stop
        );
        assert_eq!(
            stop_decision(Some(other), requested),
            StopDecision::SessionMismatch
        );
    }

    #[tokio::test]
    async fn ping_returns_running_helper_path_for_verified_core() {
        let response = ping_response(Ok(PathBuf::from("FlClashHelperService.exe")));

        assert_eq!(response.status(), STATUS_OK);
        assert_eq!(
            response.header(PROTOCOL_VERSION_HEADER).unwrap(),
            PROTOCOL_VERSION
        );
        assert_eq!(response.body(), b"FlClashHelperService.exe");
    }

    #[tokio::test]
    async fn ping_response_renders_core_verification_error() {
        let response = ping_response(Err(Error::other("Core executable SHA256 mismatch")));

        assert_eq!(response.status(), STATUS_CONFLICT);
        assert_eq!(
            response.header(PROTOCOL_VERSION_HEADER).unwrap(),
            PROTOCOL_VERSION
        );
        assert_eq!(response.body(), b"Core executable SHA256 mismatch");
    }

    #[tokio::test]
    async fn unknown_endpoints_are_not_found() {
        let response = handle_request(HttpRequest::test("GET", "/nope")).await;

        assert_eq!(response.status(), STATUS_NOT_FOUND);
    }

    #[tokio::test]
    async fn known_endpoints_reject_the_wrong_method() {
        let response = handle_request(HttpRequest::test("POST", "/ping")).await;

        assert_eq!(response.status(), STATUS_METHOD_NOT_ALLOWED);
    }

    #[tokio::test]
    async fn ping_is_available_without_authentication() {
        let response = handle_request(HttpRequest::test(
            "GET",
            &format!("/ping?coreSha256={EXPECTED_CORE_SHA256}"),
        ))
        .await;

        assert!(response.status() == STATUS_OK || response.status() == STATUS_CONFLICT);
        assert_eq!(
            response.header(PROTOCOL_VERSION_HEADER).unwrap(),
            PROTOCOL_VERSION
        );
    }

    #[tokio::test]
    async fn ping_requires_the_core_sha256_query_parameter() {
        let response = handle_request(HttpRequest::test("GET", "/ping")).await;

        assert_eq!(response.status(), STATUS_BAD_REQUEST);
        assert_eq!(
            response.header(PROTOCOL_VERSION_HEADER).unwrap(),
            PROTOCOL_VERSION
        );
    }

    #[tokio::test]
    async fn ping_rejects_a_core_sha256_that_does_not_match() {
        let requested = if EXPECTED_CORE_SHA256.starts_with('0') {
            format!("1{}", EXPECTED_CORE_SHA256.get(1..).unwrap_or(""))
        } else {
            format!("0{}", EXPECTED_CORE_SHA256.get(1..).unwrap_or(""))
        };
        assert_ne!(requested, EXPECTED_CORE_SHA256);

        let response = handle_request(HttpRequest::test(
            "GET",
            &format!("/ping?coreSha256={requested}"),
        ))
        .await;

        assert_eq!(response.status(), STATUS_CONFLICT);
        assert_eq!(
            response.header(PROTOCOL_VERSION_HEADER).unwrap(),
            PROTOCOL_VERSION
        );
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["code"], "coreSha256Mismatch");
    }

    #[tokio::test]
    async fn logs_are_available_without_authentication() {
        let response = handle_request(HttpRequest::test("GET", "/logs")).await;

        assert_eq!(response.status(), STATUS_OK);
        assert_eq!(
            response.header("content-type").unwrap(),
            "text/plain; charset=utf-8"
        );
        assert_eq!(response.header("cache-control").unwrap(), "no-store");
    }

    #[tokio::test]
    async fn a_launch_failure_carries_the_os_error_code() {
        let response = launch_failure_response(&Error::from_raw_os_error(577));

        assert_eq!(response.status(), STATUS_INTERNAL_SERVER_ERROR);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["code"], "processLaunchFailed");
        assert_eq!(body["details"]["osError"], 577);
    }

    #[tokio::test]
    async fn a_launch_failure_without_an_os_error_omits_the_details() {
        let response = launch_failure_response(&Error::other("spawn refused"));

        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["message"], "spawn refused");
        assert!(body.get("details").is_none());
    }

    #[tokio::test]
    async fn start_rejects_a_caller_supplied_core_argument() {
        let response = handle_request(
            HttpRequest::test("POST", "/start")
                .with_header("content-type", "application/json")
                .with_body(format!(
                    r#"{{"address":{},"sessionId":"0123456789abcdef0123456789abcdef","path":"attacker.exe"}}"#,
                    serde_json::to_string(ALLOWED_CORE_ADDRESS).unwrap()
                )),
        )
        .await;

        assert_eq!(response.status(), STATUS_BAD_REQUEST);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["code"], "invalidRequest");
    }

    #[tokio::test]
    #[allow(clippy::await_holding_lock)]
    async fn launch_releases_the_managed_core_before_rejecting_an_unverified_core() {
        let _state = lock_process_state();
        *lock_surviving_poison(&MANAGED_CORE) = Some(
            ManagedCore::adopt(
                "fedcba9876543210fedcba9876543210".to_string(),
                spawn_placeholder_core(),
            )
            .unwrap(),
        );

        let response = launch(StartParams {
            address: ALLOWED_CORE_ADDRESS.to_string(),
            session_id: "0123456789abcdef0123456789abcdef".to_string(),
            kernel: CoreKernel::Mihomo,
            token: None,
        });

        assert_eq!(response.status(), STATUS_CONFLICT);
        assert!(lock_surviving_poison(&MANAGED_CORE).is_none());
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["code"], "coreVerificationFailed");
    }

    #[test]
    fn a_core_that_exits_on_its_own_is_reaped() {
        let _state = lock_process_state();
        let session_id = "0123456789abcdef0123456789abcdef";
        *lock_surviving_poison(&MANAGED_CORE) =
            Some(ManagedCore::adopt(session_id.to_string(), spawn_placeholder_core()).unwrap());

        reap_exited_core(session_id);

        assert!(lock_surviving_poison(&MANAGED_CORE).is_none());
    }

    #[test]
    fn reaping_leaves_a_running_or_newer_core_owned() {
        let _state = lock_process_state();
        let session_id = "0123456789abcdef0123456789abcdef";
        *lock_surviving_poison(&MANAGED_CORE) =
            Some(ManagedCore::adopt(session_id.to_string(), spawn_placeholder_core()).unwrap());

        reap_exited_core("fedcba9876543210fedcba9876543210");
        assert!(lock_surviving_poison(&MANAGED_CORE).is_some());

        adopt_core(session_id);
        reap_exited_core(session_id);

        let mut managed = lock_surviving_poison(&MANAGED_CORE);
        assert!(managed
            .as_mut()
            .unwrap()
            .child
            .try_wait()
            .unwrap()
            .is_none());
        release_managed_core(&mut managed).unwrap();
    }

    #[tokio::test]
    #[allow(clippy::await_holding_lock)]
    async fn stop_confirms_the_exit_before_reporting_success() {
        let _state = lock_process_state();
        let session_id = "0123456789abcdef0123456789abcdef";
        adopt_core(session_id);

        let response = handle_request(
            HttpRequest::test("POST", "/stop").with_body(
                serde_json::to_vec(&StopParams {
                    session_id: session_id.to_string(),
                })
                .unwrap(),
            ),
        )
        .await;

        assert_eq!(response.status(), STATUS_OK);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["stopped"], true);
        assert!(body.get("reason").is_none());
        assert!(lock_surviving_poison(&MANAGED_CORE).is_none());
    }

    #[tokio::test]
    #[allow(clippy::await_holding_lock)]
    async fn stop_keeps_another_session_owned_and_running() {
        let _state = lock_process_state();
        adopt_core("fedcba9876543210fedcba9876543210");

        let response = handle_request(
            HttpRequest::test("POST", "/stop").with_body(
                serde_json::to_vec(&StopParams {
                    session_id: "0123456789abcdef0123456789abcdef".to_string(),
                })
                .unwrap(),
            ),
        )
        .await;

        assert_eq!(response.status(), STATUS_CONFLICT);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["reason"], "sessionMismatch");

        let mut managed = lock_surviving_poison(&MANAGED_CORE);
        let core = managed.as_mut().expect("Core stays owned");
        assert_eq!(core.session_id, "fedcba9876543210fedcba9876543210");
        assert!(core.child.try_wait().unwrap().is_none());
        release_managed_core(&mut managed).unwrap();
    }

    #[cfg(target_os = "linux")]
    fn spawn_shell_core_once_ready(script: &str) -> Child {
        let mut child = Command::new("sh")
            .args(["-c", script])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .expect("spawn shell core");
        let mut ready = String::new();
        std::io::BufReader::new(child.stdout.take().expect("piped stdout"))
            .read_line(&mut ready)
            .expect("read readiness");
        assert_eq!(ready, "ready\n");
        child
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn terminate_lets_the_core_exit_on_its_own_before_killing_it() {
        use std::os::unix::process::ExitStatusExt;

        let mut core = ManagedCore::adopt(
            "0123456789abcdef0123456789abcdef".to_string(),
            spawn_shell_core_once_ready(
                "trap 'exit 0' TERM; echo ready; while :; do sleep 0.05; done",
            ),
        )
        .unwrap();

        core.terminate().unwrap();

        let status = core.child.try_wait().unwrap().expect("Core exited");
        assert_eq!(status.code(), Some(0));
        assert_eq!(status.signal(), None);
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn terminate_kills_a_core_that_ignores_the_exit_request() {
        use std::os::unix::process::ExitStatusExt;

        let mut core = ManagedCore::adopt(
            "0123456789abcdef0123456789abcdef".to_string(),
            spawn_shell_core_once_ready("trap '' TERM; echo ready; exec sleep 30"),
        )
        .unwrap();

        core.terminate().unwrap();

        let status = core.child.try_wait().unwrap().expect("Core exited");
        assert_eq!(status.signal(), Some(libc::SIGKILL));
    }

    #[cfg(windows)]
    #[test]
    fn closing_the_job_takes_the_core_down_with_the_helper() {
        let core = ManagedCore::adopt(
            "0123456789abcdef0123456789abcdef".to_string(),
            spawn_running_core(),
        )
        .unwrap();
        let ManagedCore {
            mut child, _job, ..
        } = core;

        drop(_job);

        let deadline = Instant::now() + CORE_EXIT_TIMEOUT;
        while child.try_wait().unwrap().is_none() {
            assert!(Instant::now() < deadline, "Core outlived its job");
            thread::sleep(CORE_EXIT_POLL_INTERVAL);
        }
    }

    #[test]
    fn terminate_confirms_the_exit_of_a_running_core() {
        let mut managed = Some(
            ManagedCore::adopt(
                "0123456789abcdef0123456789abcdef".to_string(),
                spawn_running_core(),
            )
            .unwrap(),
        );

        release_managed_core(&mut managed).unwrap();

        assert!(managed.is_none());
        assert!(release_managed_core(&mut managed).is_ok());
    }

    #[tokio::test]
    async fn start_rejects_an_invalid_session_before_core_verification() {
        let response = handle_request(
            HttpRequest::test("POST", "/start").with_body(
                serde_json::to_vec(&StartParams {
                    address: ALLOWED_CORE_ADDRESS.to_string(),
                    session_id: "ABCDEF0123456789abcdef0123456789".to_string(),
                    kernel: CoreKernel::Mihomo,
                    token: None,
                })
                .unwrap(),
            ),
        )
        .await;

        assert_eq!(response.status(), STATUS_BAD_REQUEST);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["code"], "invalidRequest");
    }

    #[tokio::test]
    async fn start_rejects_missing_or_invalid_concord_token() {
        for token in [None, Some("ABCDEF0123456789abcdef0123456789".to_string())] {
            let response = handle_request(
                HttpRequest::test("POST", "/start").with_body(
                    serde_json::to_vec(&StartParams {
                        address: ALLOWED_CORE_ADDRESS.to_string(),
                        session_id: "0123456789abcdef0123456789abcdef".to_string(),
                        kernel: CoreKernel::Concord,
                        token,
                    })
                    .unwrap(),
                ),
            )
            .await;

            assert_eq!(response.status(), STATUS_BAD_REQUEST);
            let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
            assert_eq!(body["code"], "invalidRequest");
        }
    }

    fn unique_helper_temp(label: &str) -> std::path::PathBuf {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
        let seq = SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        std::env::temp_dir().join(format!(
            "flclash-helper-{label}-{}-{nanos}-{seq}",
            std::process::id()
        ))
    }

    #[test]
    fn verifies_core_sha256_in_all_build_modes() {
        let path = unique_helper_temp("core-sha256");
        let mut file = File::create(&path).unwrap();
        file.write_all(b"test").unwrap();
        drop(file);

        assert!(open_verified_core(
            &path,
            "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08"
        )
        .is_ok());
        assert_eq!(
            open_verified_core(&path, "invalid")
                .unwrap_err()
                .to_string(),
            "Core executable SHA256 mismatch"
        );
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn verifies_concord_binary_and_companion_library_together() {
        let dir = unique_helper_temp("concord");
        std::fs::create_dir_all(&dir).unwrap();
        let core = dir.join("concord");
        let tsnet = dir.join("libconcord_tsnet.so");
        std::fs::write(&core, b"test").unwrap();
        std::fs::write(&tsnet, b"test").unwrap();
        let hash = "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08";

        assert!(open_verified_concord(&core, &tsnet, hash, hash).is_ok());
        assert!(open_verified_concord(&core, &tsnet, hash, "").is_err());
        assert_eq!(
            open_verified_concord(&core, &tsnet, hash, "invalid")
                .unwrap_err()
                .to_string(),
            "Core executable SHA256 mismatch"
        );
        std::fs::remove_file(&tsnet).unwrap();
        assert!(open_verified_concord(&core, &tsnet, hash, hash).is_err());
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn parses_ping_params_for_mihomo_and_concord() {
        assert_eq!(
            parse_ping_params(Some("coreSha256=aa")),
            Some(PingParams {
                kernel: CoreKernel::Mihomo,
                core_sha256: "aa".to_string(),
                tsnet_sha256: None,
            })
        );
        assert_eq!(
            parse_ping_params(Some("concordSha256=aa")),
            Some(PingParams {
                kernel: CoreKernel::Concord,
                core_sha256: "aa".to_string(),
                tsnet_sha256: None,
            })
        );
        assert_eq!(
            parse_ping_params(Some("concordSha256=aa&concordTsnetSha256=bb")),
            Some(PingParams {
                kernel: CoreKernel::Concord,
                core_sha256: "aa".to_string(),
                tsnet_sha256: Some("bb".to_string()),
            })
        );
        assert!(parse_ping_params(Some("concordSha256=aa&extra=bb")).is_none());
        assert!(parse_ping_params(Some("coreSha256=aa&concordTsnetSha256=bb")).is_none());
        assert!(parse_ping_params(Some("concordTsnetSha256=bb")).is_none());
    }

    #[tokio::test]
    async fn ping_validates_concord_tsnet_sha256_when_present() {
        let mismatch = handle_request(HttpRequest::test(
            "GET",
            &format!("/ping?concordSha256={EXPECTED_CONCORD_CORE_SHA256}&concordTsnetSha256=bad"),
        ))
        .await;
        assert_eq!(mismatch.status(), STATUS_CONFLICT);
        let body: serde_json::Value = serde_json::from_slice(mismatch.body()).unwrap();
        assert_eq!(body["code"], "coreSha256Mismatch");

        let invalid = handle_request(HttpRequest::test(
            "GET",
            "/ping?concordSha256=aa&extra=bb",
        ))
        .await;
        assert_eq!(invalid.status(), STATUS_BAD_REQUEST);
    }

    #[test]
    fn concord_tsnet_path_is_fixed_beside_the_helper() {
        assert_eq!(
            concord_tsnet_path().unwrap().file_name().unwrap(),
            std::ffi::OsStr::new(env!("CONCORD_TSNET_NAME"))
        );
    }

    #[tokio::test]
    #[allow(clippy::await_holding_lock)]
    async fn stop_is_available_without_authentication() {
        let _state = lock_process_state();
        let response = handle_request(
            HttpRequest::test("POST", "/stop").with_body(
                serde_json::to_vec(&StopParams {
                    session_id: "0123456789abcdef0123456789abcdef".to_string(),
                })
                .unwrap(),
            ),
        )
        .await;

        assert_eq!(response.status(), STATUS_OK);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["sessionId"], "0123456789abcdef0123456789abcdef");
        assert_eq!(body["stopped"], false);
        assert_eq!(body["reason"], "notRunning");
    }

    #[tokio::test]
    async fn stop_requires_a_session_json_body() {
        let response = handle_request(HttpRequest::test("POST", "/stop").with_body("")).await;

        assert_eq!(response.status(), STATUS_BAD_REQUEST);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["code"], "invalidRequest");
    }

    #[tokio::test]
    async fn stop_rejects_unknown_fields() {
        let response = handle_request(
            HttpRequest::test("POST", "/stop")
                .with_header("content-type", "application/json")
                .with_body(r#"{"sessionId":"0123456789abcdef0123456789abcdef","force":true}"#),
        )
        .await;

        assert_eq!(response.status(), STATUS_BAD_REQUEST);
        let body: serde_json::Value = serde_json::from_slice(response.body()).unwrap();
        assert_eq!(body["code"], "invalidRequest");
    }

    #[test]
    fn core_path_is_fixed_beside_the_helper() {
        assert_eq!(
            core_path().unwrap().file_name().unwrap(),
            std::ffi::OsStr::new(env!("CORE_NAME"))
        );
    }

    #[tokio::test]
    async fn browser_origins_and_rebound_hosts_cannot_reach_any_endpoint() {
        for (method, path) in [
            ("GET", "/ping"),
            ("GET", "/logs"),
            ("POST", "/start"),
            ("POST", "/stop"),
        ] {
            for (header, value) in [
                ("origin", "https://attacker.test"),
                ("origin", "null"),
                ("host", "attacker.test:47890"),
            ] {
                let response =
                    handle_request(HttpRequest::test(method, path).with_header(header, value))
                        .await;
                assert_eq!(response.status(), STATUS_FORBIDDEN);
                assert!(response.header("access-control-allow-origin").is_none());
            }
        }
        for host in ["127.0.0.1:47890", "localhost:47890", "FlClashHelperService"] {
            let response =
                handle_request(HttpRequest::test("GET", "/logs").with_header("host", host)).await;
            assert_eq!(response.status(), STATUS_OK);
        }
    }

    #[tokio::test]
    async fn state_changes_are_size_limited() {
        let oversized = " ".repeat(MAX_REQUEST_BODY_BYTES as usize + 1);
        for path in ["/start", "/stop"] {
            let response =
                handle_request(HttpRequest::test("POST", path).with_body(oversized.clone())).await;
            assert_eq!(response.status(), STATUS_PAYLOAD_TOO_LARGE);
            assert_eq!(response.header("connection"), Some("close"));

            let response = handle_request(HttpRequest::test("POST", path)).await;
            assert_eq!(response.status(), STATUS_LENGTH_REQUIRED);
        }
    }

    #[cfg(not(target_os = "linux"))]
    #[test]
    fn only_accepts_random_core_pipe_namespace() {
        assert!(is_allowed_core_address(
            r"\\.\pipe\FlClashCore_0123456789abcdef0123456789abcdef"
        ));
        assert!(!is_allowed_core_address(r"\\.\pipe\FlClashCore"));
        assert!(!is_allowed_core_address(
            r"\\.\pipe\Other_0123456789abcdef0123456789abcdef"
        ));
        assert!(!is_allowed_core_address(
            r"\\.\pipe\FlClashCore_0123456789abcdef"
        ));
        assert!(!is_allowed_core_address(
            r"\\.\pipe\FlClashCore_0123456789abcdef0123456789abcdeg"
        ));
        assert!(!is_allowed_core_address(
            r"\\.\pipe\FlClashCore_ABCDEF0123456789abcdef0123456789"
        ));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn only_accepts_random_core_socket_namespace() {
        assert!(is_allowed_core_address("/tmp/FlClashSocket_4821.sock"));
        assert!(!is_allowed_core_address("/tmp/FlClashSocket_.sock"));
        assert!(!is_allowed_core_address("/tmp/FlClashSocket_4821"));
        assert!(!is_allowed_core_address("/tmp/Other_4821.sock"));
        assert!(!is_allowed_core_address("/tmp/FlClashSocket_../x.sock"));
        assert!(!is_allowed_core_address(
            "/tmp/FlClashSocket_12345678901.sock"
        ));
    }

    #[test]
    fn a_poisoned_lock_still_hands_out_the_guarded_value() {
        let mutex = Mutex::new(7);
        let _ = std::panic::catch_unwind(|| {
            let _guard = mutex.lock().unwrap();
            panic!("poison the lock");
        });

        assert!(mutex.lock().is_err());
        assert_eq!(*lock_surviving_poison(&mutex), 7);
    }

    #[test]
    fn logging_survives_a_panic_that_poisoned_the_log_buffer() {
        let _ = std::panic::catch_unwind(|| {
            let _guard = LOGS.lock().unwrap();
            panic!("poison the log buffer");
        });

        log_message("helper still logs after poisoning".to_string());

        assert!(lock_surviving_poison(&LOGS)
            .iter()
            .any(|entry| entry == "helper still logs after poisoning"));
    }
}
