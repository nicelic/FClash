import 'package:rust_api/rust_api.dart';

/// The addresses of [include] that [exclude] leaves, as the fewest CIDR
/// blocks that cover them, IPv4 first. With [wholeWhenEmpty], a family
/// [include] names no block of counts as its whole address space. Entries that
/// do not parse are ignored.
List<String> subtractCidrs(
  Iterable<String> include,
  Iterable<String> exclude, {
  bool wholeWhenEmpty = false,
}) {
  return RustUtilsFfi.instance.subtractCidrs(
    include,
    exclude,
    wholeWhenEmpty: wholeWhenEmpty,
  );
}

Future<List<String>> subtractCidrsTask(
  List<String> include,
  List<String> exclude, {
  bool wholeWhenEmpty = false,
}) {
  return Future.value(
    subtractCidrs(include, exclude, wholeWhenEmpty: wholeWhenEmpty),
  );
}

/// As strict as Go's netip.ParsePrefix, since the core fails a whole config or
/// update on one CIDR that parser refuses.
bool isCidr(String value) {
  return RustUtilsFfi.instance.isValidCidr(value);
}
