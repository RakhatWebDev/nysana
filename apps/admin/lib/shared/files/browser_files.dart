// Picking a file and saving one from the console. The console is a web
// page; on other platforms (tests on the VM) these do nothing.

export 'browser_files_stub.dart'
    if (dart.library.js_interop) 'browser_files_web.dart';
