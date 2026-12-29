// Runs the DrimLink UI in a browser and reloads it when a file in lib/ changes.
//   dart tool/preview/run.dart [port]
import 'dart:async';
import 'dart:io';

Future<void> main(List<String> args) async {
  final port = args.isEmpty ? '5317' : args.first;
  final previewDir = File.fromUri(Platform.script).parent.path;
  // <flutter>/bin/cache/dart-sdk/bin/dart -> <flutter>/bin
  final flutterBin =
      File(Platform.resolvedExecutable).parent.parent.parent.parent.path;
  final ext = Platform.isWindows ? '.bat' : '';
  final flutter = '$flutterBin/flutter$ext';

  Future<void> step(String exe, List<String> arguments) async {
    final p = await Process.start(exe, arguments,
        workingDirectory: previewDir, mode: ProcessStartMode.inheritStdio);
    final code = await p.exitCode;
    if (code != 0) exit(code);
  }

  await step(flutter, ['pub', 'get']);
  final wasm = File('$previewDir/web/sqlite3.wasm');
  if (!wasm.existsSync()) {
    // The release sqflite_common_ffi_web 1.3.2 pins. Its own setup command also
    // builds a shared worker, which the preview does not use.
    final request = await HttpClient().getUrl(Uri.parse(
        'https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.9.3/sqlite3.wasm'));
    final response = await request.close();
    if (response.statusCode != 200) {
      stderr.writeln('Could not download sqlite3.wasm: HTTP ${response.statusCode}');
      exit(1);
    }
    final bytes = await response.expand((chunk) => chunk).toList();
    await wasm.writeAsBytes(bytes);
  }

  final app = await Process.start(
    flutter,
    ['run', '-d', 'web-server', '--web-hostname', 'localhost', '--web-port', port],
    workingDirectory: previewDir,
  );
  app.stdout.listen(stdout.add);
  app.stderr.listen(stderr.add);

  Timer? pending;
  void onChange(FileSystemEvent event) {
    if (!event.path.endsWith('.dart')) return;
    // Editors write a file several times per save.
    pending?.cancel();
    pending = Timer(const Duration(milliseconds: 400), () => app.stdin.write('r'));
  }

  for (final dir in ['$previewDir/lib', '$previewDir/../../lib']) {
    Directory(dir).watch(recursive: true).listen(onChange);
  }
  exit(await app.exitCode);
}
