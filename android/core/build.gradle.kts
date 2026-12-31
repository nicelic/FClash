import com.android.build.api.dsl.LibraryExtension
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.io.ByteArrayOutputStream
import javax.inject.Inject

plugins {
    id("com.android.library")
}

extensions.configure<LibraryExtension> {
    namespace = "com.follow.clash.core"
    compileSdk = libs.versions.compileSdk.get().toInt()
    ndkVersion = libs.versions.ndkVersion.get()

    defaultConfig {
        minSdk = libs.versions.minSdk.get().toInt()
        consumerProguardFiles("consumer-rules.pro")
        externalNativeBuild {
            cmake {
                arguments("-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON")
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

val platformTargets =
    linkedMapOf(
        "android-arm" to "arm:7:armeabi-v7a:armv7a-linux-androideabi",
        "android-arm64" to "arm64::arm64-v8a:aarch64-linux-android",
        "android-x64" to "amd64::x86_64:x86_64-linux-android",
    )
val selectedTargets =
    (rootProject.findProperty("target-platform") as String?)
        ?.split(",")
        ?.map {
            platformTargets[it.trim()]
                ?: throw GradleException("No Core for Flutter target platform $it")
        }
        ?: platformTargets.values.toList()

val liteBuild =
    (rootProject.findProperty("flclashLite") as String?)?.toBooleanStrictOrNull() ?: false

val isWindows = System.getProperty("os.name").startsWith("Windows")

// Gradle started from Android Studio sees the PATH of the GUI session, which leaves out Homebrew and the Go installer.
val goExecutablePath =
    providers.provider {
        val name = if (isWindows) "go.exe" else "go"
        val home = System.getProperty("user.home")
        val searchPath =
            System.getenv("PATH").orEmpty().split(File.pathSeparator) +
                listOf("/opt/homebrew/bin", "/usr/local/bin", "/usr/local/go/bin", "$home/go/bin")
        searchPath
            .filter { it.isNotEmpty() }
            .map { File(it, name) }
            .firstOrNull { it.canExecute() }
            ?.path
            ?: throw GradleException("The Android Core build needs Go on PATH")
    }

val goModule = rootProject.layout.projectDirectory.dir("../core")
val coreLibraryName = "clash"

val buildConfig =
    providers.fileContents(rootProject.layout.projectDirectory.file("../build_config.yaml")).asText.map { text ->
        text.lines()
            .mapNotNull { Regex("""^(\w+):\s*(.*?)\s*$""").find(it)?.destructured }
            .associate { (key, value) -> key to value.trim('"', '\'') }
    }

val mihomoVersion =
    providers.fileContents(rootProject.layout.projectDirectory.file("../mihomo-version.txt")).asText.map { text ->
        if (text.startsWith("\uFEFF")) throw GradleException("mihomo-version.txt must not contain a UTF-8 BOM")
        text.trim().also { version ->
            if (!Regex("^v\\d+\\.\\d+\\.\\d+$").matches(version)) {
                throw GradleException("mihomo-version.txt must contain exactly vMAJOR.MINOR.PATCH, got: $version")
            }
        }
    }

abstract class BuildCoreCShared : DefaultTask() {
    @get:Inject
    abstract val execOperations: ExecOperations

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    @get:Internal
    abstract val moduleDirectory: DirectoryProperty

    @get:Internal
    abstract val goExecutable: Property<String>

    @get:Input
    abstract val goVersion: Property<String>

    @get:Input
    abstract val targets: ListProperty<String>

    @get:Input
    abstract val goarm64: Property<String>

    @get:Input
    abstract val androidApi: Property<Int>

    @get:Input
    abstract val tags: Property<String>

    @get:Input
    abstract val ldflags: Property<String>

    @get:Internal
    abstract val ndkDirectory: DirectoryProperty

    @get:Input
    abstract val ndkVersion: Property<String>

    @get:Input
    abstract val libraryName: Property<String>

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    private fun resolveClang(ndkRoot: File, clangPrefix: String, api: Int): String {
        val prebuiltRoot = File(ndkRoot, "toolchains/llvm/prebuilt")
        val hostDir = prebuiltRoot.listFiles()
            ?.firstOrNull { it.isDirectory && File(it, "bin").isDirectory }
            ?: throw GradleException("No LLVM prebuilt toolchain found under ${prebuiltRoot.path}")
        val binDir = File(hostDir, "bin")
        val base = "$clangPrefix$api-clang"
        val windowsCmd = File(binDir, "$base.cmd")
        if (windowsCmd.exists()) return windowsCmd.path
        val direct = File(binDir, base)
        if (direct.canExecute()) return direct.path
        throw GradleException("Missing NDK clang compiler ${direct.path}")
    }

    @TaskAction
    fun buildLibraries() {
        val go = goExecutable.get()
        val ndkRoot = ndkDirectory.get().asFile
        val api = androidApi.get()
        val outRoot = outputDirectory.get().asFile
        outRoot.deleteRecursively()
        outRoot.mkdirs()

        val godebug = ByteArrayOutputStream()
        execOperations.exec {
            workingDir(moduleDirectory)
            environment("CGO_ENABLED", "0")
            commandLine(go, "list", "-f", "{{.DefaultGODEBUG}}", "./cmd/core")
            standardOutput = godebug
        }
        val godebugValue = godebug.toString().trim()
        if (godebugValue.isEmpty()) {
            throw GradleException("go list returned empty DefaultGODEBUG")
        }
        val finalLdflags =
            "${ldflags.get()} -X=runtime.godebugDefault=$godebugValue".trim()

        for (spec in targets.get()) {
            val parts = spec.split(":")
            val goarch = parts[0]
            val goarm = parts[1]
            val abi = parts[2]
            val clangPrefix = parts[3]
            val cc = resolveClang(ndkRoot, clangPrefix, api)
            val abiDir = File(outRoot, abi).apply { mkdirs() }
            val soFile = File(abiDir, "lib${libraryName.get()}.so")
            val headerFile = File(abiDir, "lib${libraryName.get()}.h")

            execOperations.exec {
                workingDir(moduleDirectory)
                environment("CGO_ENABLED", "1")
                environment("GOOS", "android")
                environment("GOARCH", goarch)
                if (goarm.isNotEmpty()) {
                    environment("GOARM", goarm)
                }
                if (goarch == "arm64" && goarm64.get().isNotEmpty()) {
                    environment("GOARM64", goarm64.get())
                }
                environment("CC", cc)
                environment("CGO_LDFLAGS", "-Wl,-z,max-page-size=16384")
                commandLine(
                    go,
                    "build",
                    "-buildmode=c-shared",
                    "-trimpath",
                    "-buildvcs=false",
                    "-tags=${tags.get()}",
                    "-ldflags=$finalLdflags",
                    "-o",
                    soFile.path,
                    "./androidffi",
                )
            }
            if (headerFile.exists()) {
                headerFile.delete()
            }
        }
    }
}

val buildCore =
    tasks.register<BuildCoreCShared>("buildCore") {
        sources.from(
            fileTree(goModule) {
                exclude("**/*_test.go", "**/testdata/**", "cmd/**", "Clash.Meta/.github/**")
            },
        )
        moduleDirectory.set(goModule)
        goExecutable.set(goExecutablePath)
        goVersion.set(
            goExecutablePath
                .flatMap { go -> providers.exec { commandLine(go, "env", "GOVERSION") }.standardOutput.asText }
                .map { it.trim() },
        )
        targets.set(selectedTargets)
        goarm64.set(providers.gradleProperty("goarm64").orElse(""))
        androidApi.set(libs.versions.minSdk.get().toInt())
        tags.set(buildConfig.map { config ->
            val rawTags = config["tags"]
            if (rawTags != null && rawTags.isBlank()) {
                throw GradleException("build_config.yaml tags must not be blank")
            }
            val configured = (rawTags ?: "with_gvisor")
                .split(Regex("\\s+"))
                .filter(String::isNotEmpty)
                .filterNot { liteBuild && it == "with_gvisor" }
            (configured + "cmfa").distinct().joinToString(" ")
        })
        ldflags.set(
            mihomoVersion.flatMap { version ->
                buildConfig.map { config ->
                    val flags = config["go_ldflags"].orEmpty().split(" ").filter(String::isNotEmpty)
                    (flags + listOfNotNull(
                        version.takeIf { it.isNotEmpty() }?.let {
                            "-X=github.com/metacubex/mihomo/constant.Version=$it"
                        },
                    )).joinToString(" ")
                }
            },
        )
        ndkDirectory.set(androidComponents.sdkComponents.ndkDirectory)
        ndkVersion.set(libs.versions.ndkVersion)
        libraryName.set(coreLibraryName)
        outputDirectory.set(layout.buildDirectory.dir("generated/coreJniLibs"))
    }

val verifyConcordJniLibs =
    tasks.register("verifyConcordJniLibs") {
        val jniLibsDir = layout.projectDirectory.dir("src/main/jniLibs").asFile
        val requiredAbis = selectedTargets.map { it.split(":")[2] }
        doLast {
            val requireConcord = System.getenv("FLCLASH_REQUIRE_CONCORD") == "1"
            for (abi in requiredAbis) {
                val abiDir = File(jniLibsDir, abi)
                val core = File(abiDir, "libconcord.so")
                val tsnet = File(abiDir, "libconcord_tsnet.so")
                val hasCore = core.isFile && !java.nio.file.Files.isSymbolicLink(core.toPath()) && core.length() > 0L
                val hasTsnet = tsnet.isFile && !java.nio.file.Files.isSymbolicLink(tsnet.toPath()) && tsnet.length() > 0L
                if (requireConcord && (!hasCore || !hasTsnet)) {
                    throw GradleException(
                        "Missing required Concord Android libraries for $abi under ${abiDir.path}",
                    )
                }
                if (hasCore != hasTsnet) {
                    throw GradleException(
                        "Concord core and companion library must both be staged for $abi under ${abiDir.path}",
                    )
                }
            }
        }
    }

tasks.matching { it.name.startsWith("merge") && it.name.endsWith("JniLibFolders") }.configureEach {
    dependsOn(verifyConcordJniLibs)
}

androidComponents {
    onVariants { variant ->
        variant.sources.jniLibs?.addGeneratedSourceDirectory(buildCore, BuildCoreCShared::outputDirectory)
    }
}
