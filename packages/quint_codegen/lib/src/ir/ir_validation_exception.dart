class IrValidationException implements Exception {
  const IrValidationException(this.code, this.path, this.message);

  final String code;
  final String path;
  final String message;

  @override
  String toString() => 'IrValidationException($code at $path): $message';
}
