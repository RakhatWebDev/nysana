/// Without `dart:io` (the web) there is no `IOException`: the browser's
/// failures arrive as `http.ClientException`.
bool isIoError(Object error) => false;
