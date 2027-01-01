import 'dart:io';

import 'package:fl_clash/common/disk_write_center.dart';

/// The prefix mihomo's `age.DecryptBytes` tells an encrypted config by.
const _ageArmorHeader = '-----BEGIN AGE ENCRYPTED FILE-----';

bool isAgeEncryptedBytes(List<int> bytes) {
  if (bytes.length < _ageArmorHeader.length) {
    return false;
  }
  return String.fromCharCodes(bytes.sublist(0, _ageArmorHeader.length)) ==
      _ageArmorHeader;
}

extension FileExt on File {
  Future<void> safeCopy(String newPath) {
    return DiskWriteCenter.instance.copyFile(path, newPath);
  }

  Future<bool> get isAgeEncrypted async {
    final head = await openRead(
      0,
      _ageArmorHeader.length,
    ).expand((chunk) => chunk).toList();
    return String.fromCharCodes(head) == _ageArmorHeader;
  }

  Future<File> safeWriteAsString(String str) async {
    await DiskWriteCenter.instance.writeTextAtomic(path, str);
    return this;
  }

  Future<File> safeWriteAsBytes(List<int> bytes) async {
    await DiskWriteCenter.instance.writeBytesAtomic(path, bytes);
    return this;
  }

  /// Writes route through [DiskWriteCenter] and Rust's WriteCenter so writers
  /// to the same file never overlap or leave partial content on crash.
  Future<void> writeAsStringAtomically(String content) {
    return DiskWriteCenter.instance.writeTextAtomicWithTemp(
      path,
      '$path.$pid.tmp',
      content,
    );
  }
}

extension FileSystemEntityExt on FileSystemEntity {
  Future<void> safeDelete({bool recursive = false}) {
    return DiskWriteCenter.instance.deletePath(path, recursive: recursive);
  }
}

Future<void> safeDeletePath(String path) {
  return DiskWriteCenter.instance.deletePath(path, recursive: true);
}
