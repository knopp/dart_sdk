#!/usr/bin/env dart
// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// Run Dart JIT/AOT tests and `run_vm_tests` on an OpenHarmony (OHOS) device
/// or Oniro QEMU emulator via `hdc`.
///
/// When Oniro QEMU is launched with `--shared-dir <DART_SDK_ROOT>` (mounted at
/// /mnt/host), this script executes binaries directly from /mnt/host with
/// cwd=/mnt/host (only pushing libc++_shared.so). Otherwise it pushes binaries
/// to /data/local/tmp/dart_tests.
///
/// Examples:
///   dart tools/run_ohos_tests.dart --target=127.0.0.1:55556 --ci
///   dart tools/run_ohos_tests.dart --target=127.0.0.1:55556 --ffi
///   dart tools/run_ohos_tests.dart --target=127.0.0.1:55556 --io
///   dart tools/run_ohos_tests.dart --target=127.0.0.1:55556 --filter='^(Directory|File|OS_|DuplicateRX|Ffi)'
///   dart tools/run_ohos_tests.dart --target=127.0.0.1:55556 DuplicateRXVirtualMemory
library;

import 'dart:io';

import 'package:args/args.dart';

const _devEcoNdkMac =
    '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/native';
const _devEcoHdcMac =
    '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc';
const _remoteDir = '/data/local/tmp/dart_tests';

const _ciVmFilter =
    r'^(Directory|File|OpenUri|ParseUri|GetRandomBytes|OS_|VirtualMemory|DuplicateRX|Ffi|NativeCalling|Thread|Signal|Timeline|Profiler)';

const _ciFfiTests = [
  'abi_test',
  'abi_specific_int_test',
  'c_types_test',
  'function_callbacks_test',
  'isolate_local_function_callbacks_test',
  'many_listener_callbacks_test',
  'function_callbacks_many_test',
];

const _ciIoTests = [
  'platform_test',
  'file_test',
  'directory_test',
  'file_system_watcher_test',
  'process_run_output_test',
  'socket_bind_test',
  'raw_socket_test',
  'http_basic_test',
  'secure_socket_test',
];

ArgParser _buildParser() => ArgParser()
  ..addOption(
    'build-dir',
    defaultsTo: Platform.isMacOS ? 'xcodebuild/DebugOhosARM64' : 'out/DebugOhosARM64',
    help: 'Build dir relative to SDK root.',
  )
  ..addOption(
    'arch',
    abbr: 'a',
    defaultsTo: 'arm64',
    allowed: ['arm64', 'arm64c', 'x64', 'x64c', 'arm'],
    help: 'Target arch for libc++_shared.so.',
  )
  ..addOption(
    'target',
    abbr: 't',
    help: 'Specific hdc target (e.g. 127.0.0.1:55556; auto-connects if host:port).',
  )
  ..addOption(
    'ndk',
    help: 'OpenHarmony native NDK path (overrides OHOS_NDK_HOME).',
  )
  ..addOption(
    'hdc',
    help: 'Path to hdc binary (overrides HDC / auto-detection).',
  )
  ..addFlag(
    'push',
    defaultsTo: true,
    help: 'Push libc++_shared.so (and binaries when not using --shared-dir).',
  )
  ..addFlag(
    'stripped',
    defaultsTo: true,
    help: 'Use exe.stripped/ binaries when available.',
  )
  ..addFlag(
    'list',
    negatable: false,
    help: 'List available Pass run_vm_tests on the device.',
  )
  ..addFlag(
    'ci',
    negatable: false,
    help: 'Run full post-rebase OHOS CI suite (VM platform + FFI JIT/AOT + dart:io).',
  )
  ..addFlag(
    'smoke',
    negatable: false,
    help: 'Run quick dart JIT smoke test + core OHOS VM tests.',
  )
  ..addFlag(
    'ffi',
    negatable: false,
    help: 'Compile & run FFI tests in both JIT and AOT.',
  )
  ..addFlag(
    'io',
    negatable: false,
    help: 'Run dart:io integration tests (tests/standalone/io/).',
  )
  ..addOption(
    'filter',
    help: 'Run all Pass run_vm_tests matching regex.',
  )
  ..addFlag(
    'help',
    abbr: 'h',
    negatable: false,
    help: 'Show this help message.',
  );

void _usage(ArgParser parser) {
  stdout.writeln('Usage: dart tools/run_ohos_tests.dart [options] [test_name...]\n');
  stdout.writeln(parser.usage);
}

String _findHdc(String explicit) {
  if (explicit.isNotEmpty && File(explicit).existsSync()) return explicit;
  final whichCmd = Platform.isWindows ? 'where' : 'which';
  final res = Process.runSync(whichCmd, ['hdc']);
  if (res.exitCode == 0) {
    final found = (res.stdout as String).trim().split('\n').first.trim();
    if (found.isNotEmpty) return found;
  }
  if (Platform.isMacOS && File(_devEcoHdcMac).existsSync()) {
    return _devEcoHdcMac;
  }
  stderr.writeln(
    'Error: hdc not found. Set HDC=/path/to/hdc, pass --hdc, or install DevEco Studio.',
  );
  exit(1);
}

String _tripleForArch(String arch) {
  switch (arch) {
    case 'arm64':
    case 'arm64c':
      return 'aarch64-linux-ohos';
    case 'x64':
    case 'x64c':
      return 'x86_64-linux-ohos';
    case 'arm':
      return 'arm-linux-ohos';
    default:
      stderr.writeln("Error: unsupported arch '$arch'");
      exit(1);
  }
}

class _Hdc {
  _Hdc(this.bin, this.target);
  final String bin;
  final String target;

  ProcessResult run(List<String> args) =>
      Process.runSync(bin, ['-t', target, ...args]);

  String shell(String command) {
    final res = run(['shell', command]);
    return (res.stdout as String).replaceAll('\r', '');
  }

  ({int exitCode, String output}) shellWithExitCode(String command) {
    stdout.writeln('\$ $command');
    final raw = shell('($command) 2>&1; echo __RC__:\$?');
    final match = RegExp(r'__RC__:(\d+)\s*$').firstMatch(raw);
    final code = match != null ? int.parse(match.group(1)!) : -1;
    final output = match != null ? raw.substring(0, match.start) : raw;
    if (output.isNotEmpty) {
      stdout.write(output);
      if (!output.endsWith('\n')) stdout.writeln();
    }
    return (exitCode: code, output: output);
  }

  void send(String localPath, String remotePath) {
    final res = run(['file', 'send', localPath, remotePath]);
    if (res.exitCode != 0) {
      stderr.writeln('hdc file send failed ($localPath -> $remotePath):');
      stderr.writeln(res.stdout);
      stderr.writeln(res.stderr);
      exit(res.exitCode);
    }
  }
}

Future<int> _runLocal(
  String exe,
  List<String> args, {
  required String workingDirectory,
}) async {
  final proc = await Process.start(
    exe,
    args,
    workingDirectory: workingDirectory,
    mode: ProcessStartMode.inheritStdio,
  );
  return proc.exitCode;
}

({int passed, int failed}) _runVmTests({
  required _Hdc hdc,
  required List<String> tests,
  required String remoteCwd,
  required String remoteBinDir,
  required String remoteBuildDir,
}) {
  stdout.writeln('==> [VM] Running ${tests.length} run_vm_tests on device...');
  var passed = 0;
  var failed = 0;
  final failedNames = <String>[];

  for (final t in tests) {
    final res = hdc.shellWithExitCode(
      'cd "$remoteCwd" && LD_LIBRARY_PATH="$_remoteDir" '
      '"$remoteBinDir/run_vm_tests" '
      '--dfe="$remoteBuildDir/kernel-service.dart.snapshot" "$t"',
    );
    if (res.exitCode == 0) {
      passed++;
    } else {
      failed++;
      failedNames.add(t);
      stdout.writeln('  [FAIL] $t (exit=${res.exitCode})');
    }
  }

  if (failedNames.isNotEmpty) {
    stdout.writeln('  Failed VM tests: ${failedNames.join(' ')}');
  }
  stdout.writeln('==> [VM] Summary: $passed passed, $failed failed');
  return (passed: passed, failed: failed);
}

String _findHostGenSnapshot(String buildDir) {
  for (final dir in Directory(buildDir).listSync().whereType<Directory>()) {
    final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (name.startsWith('clang_')) {
      final candidate = '${dir.path}/gen_snapshot';
      if (File(candidate).existsSync()) return candidate;
    }
  }
  final fallback = '$buildDir/gen_snapshot';
  if (File(fallback).existsSync()) return fallback;
  stderr.writeln("Error: host gen_snapshot not found under '$buildDir'.");
  exit(1);
}

Future<({int passed, int failed})> _runFfiTests({
  required _Hdc hdc,
  required String sdkRoot,
  required String buildDir,
  required String remoteBinDir,
  required String remoteBuildDir,
  required List<String> ffiTests,
}) async {
  stdout.writeln('==> [FFI] Running ${ffiTests.length} FFI tests in JIT + AOT...');
  final aotOutDir = Directory('$buildDir/ffi_aot_tests')..createSync(recursive: true);
  final hostDart = '$sdkRoot/tools/sdks/dart-sdk/bin/dart';
  final hostGenSnapshot = _findHostGenSnapshot(buildDir);
  final ldPath = '$_remoteDir:$remoteBuildDir';
  var passed = 0;
  var failed = 0;

  for (final t in ffiTests) {
    final dill = '${aotOutDir.path}/$t.dill';
    final aot = '${aotOutDir.path}/$t.aot';
    var rc = await _runLocal(
      hostDart,
      [
        'pkg/vm/bin/gen_kernel.dart',
        '--aot',
        '--packages=.dart_tool/package_config.json',
        '--platform=$buildDir/vm_platform.dill',
        '-o',
        dill,
        'tests/ffi/$t.dart',
      ],
      workingDirectory: sdkRoot,
    );
    if (rc == 0) {
      rc = await _runLocal(
        hostGenSnapshot,
        ['--snapshot-kind=app-aot-elf', '--elf=$aot', dill],
        workingDirectory: sdkRoot,
      );
    }

    final jitRes = hdc.shellWithExitCode(
      'cd /mnt/host && LD_LIBRARY_PATH=$ldPath $remoteBinDir/dart '
      '--packages=/mnt/host/.dart_tool/package_config.json '
      '/mnt/host/tests/ffi/$t.dart',
    );
    if (jitRes.exitCode == 0) {
      stdout.writeln('  [PASS] JIT $t');
      passed++;
    } else {
      stdout.writeln('  [FAIL] JIT $t (exit=${jitRes.exitCode})');
      failed++;
    }

    if (rc != 0) {
      stdout.writeln('  [FAIL] AOT $t (compile failed)');
      failed++;
      continue;
    }

    final aotRes = hdc.shellWithExitCode(
      'cd /mnt/host && LD_LIBRARY_PATH=$ldPath $remoteBinDir/dartaotruntime '
      '$remoteBuildDir/ffi_aot_tests/$t.aot',
    );
    if (aotRes.exitCode == 0) {
      stdout.writeln('  [PASS] AOT $t');
      passed++;
    } else {
      stdout.writeln('  [FAIL] AOT $t (exit=${aotRes.exitCode})');
      failed++;
    }
  }
  stdout.writeln('==> [FFI] Summary: $passed passed, $failed failed');
  return (passed: passed, failed: failed);
}

({int passed, int failed}) _runIoTests({
  required _Hdc hdc,
  required String remoteBinDir,
  required String remoteBuildDir,
  required List<String> ioTests,
}) {
  stdout.writeln('==> [IO] Running ${ioTests.length} dart:io tests in JIT...');
  final ldPath = '$_remoteDir:$remoteBuildDir';
  var passed = 0;
  var failed = 0;

  for (final t in ioTests) {
    final res = hdc.shellWithExitCode(
      'cd /mnt/host && LD_LIBRARY_PATH=$ldPath $remoteBinDir/dart '
      '--packages=/mnt/host/.dart_tool/package_config.json '
      '/mnt/host/tests/standalone/io/$t.dart',
    );
    if (res.exitCode == 0) {
      stdout.writeln('  [PASS] IO $t');
      passed++;
    } else {
      stdout.writeln('  [FAIL] IO $t (exit=${res.exitCode})');
      failed++;
    }
  }
  stdout.writeln('==> [IO] Summary: $passed passed, $failed failed');
  return (passed: passed, failed: failed);
}

Future<void> main(List<String> arguments) async {
  final parser = _buildParser();
  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr.writeln('Error: ${e.message}\n');
    _usage(parser);
    exit(1);
  }

  if (args.flag('help')) {
    _usage(parser);
    exit(0);
  }

  final scriptFile = File.fromUri(Platform.script).resolveSymbolicLinksSync();
  final sdkRoot = File(scriptFile).parent.parent.path;

  final buildRel = args.option('build-dir')!;
  final arch = args.option('arch')!;
  var target = args.option('target') ?? '';
  var ohosNdk = args.option('ndk') ?? Platform.environment['OHOS_NDK_HOME'] ?? '';
  final hdcBin = _findHdc(args.option('hdc') ?? Platform.environment['HDC'] ?? '');
  final doPush = args.flag('push');
  final useStripped = args.flag('stripped');
  final listOnly = args.flag('list');
  final runCi = args.flag('ci');
  final runSmoke = args.flag('smoke');
  final runFfi = args.flag('ffi');
  final runIo = args.flag('io');
  final filter = args.option('filter') ?? '';
  final tests = List<String>.from(args.rest);

  if (ohosNdk.isEmpty && Platform.isMacOS && Directory(_devEcoNdkMac).existsSync()) {
    ohosNdk = _devEcoNdkMac;
  }
  final triple = _tripleForArch(arch);
  final buildDir = '$sdkRoot/$buildRel';

  List<String> listTargets() {
    final res = Process.runSync(hdcBin, ['list', 'targets']);
    return (res.stdout as String)
        .replaceAll('\r', '')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && l != '[Empty]')
        .toList();
  }

  if (target.contains(':') && !listTargets().contains(target)) {
    Process.runSync(hdcBin, ['tconn', target]);
  }
  if (target.isEmpty) {
    final connected = listTargets();
    if (connected.isNotEmpty) target = connected.first;
  }
  if (target.isEmpty) {
    stderr.writeln('Error: no OHOS device or emulator connected.');
    exit(1);
  }

  final hdc = _Hdc(hdcBin, target);
  stdout.writeln('==> Target: $target');
  stdout.write(hdc.shell('uname -a'));

  final binSubdirRel = (useStripped && Directory('$buildDir/exe.stripped').existsSync())
      ? '$buildRel/exe.stripped'
      : buildRel;

  final useSharedHost = hdc
          .shell('test -x /mnt/host/$binSubdirRel/run_vm_tests && echo YES')
          .trim() ==
      'YES';

  final remoteCwd = useSharedHost ? '/mnt/host' : _remoteDir;
  final remoteBinDir = useSharedHost ? '/mnt/host/$binSubdirRel' : _remoteDir;
  final remoteBuildDir = useSharedHost ? '/mnt/host/$buildRel' : _remoteDir;
  if (useSharedHost) {
    stdout.writeln('==> Using QEMU shared SDK root at /mnt/host');
  }

  if (doPush) {
    final libcxx = '$ohosNdk/llvm/lib/$triple/libc++_shared.so';
    if (!File(libcxx).existsSync()) {
      stderr.writeln("Error: libc++_shared.so not found at '$libcxx'");
      exit(1);
    }
    hdc.shell('mkdir -p $_remoteDir');
    hdc.send(libcxx, '$_remoteDir/libc++_shared.so');
    if (!useSharedHost) {
      stdout.writeln('==> Pushing binaries to $_remoteDir...');
      hdc.send('$sdkRoot/$binSubdirRel/run_vm_tests', '$_remoteDir/run_vm_tests');
      hdc.send('$sdkRoot/$binSubdirRel/dart', '$_remoteDir/dart');
      if (File('$sdkRoot/$binSubdirRel/dartvm').existsSync()) {
        hdc.send('$sdkRoot/$binSubdirRel/dartvm', '$_remoteDir/dartvm');
      }
      if (File('$sdkRoot/$binSubdirRel/dartaotruntime').existsSync()) {
        hdc.send('$sdkRoot/$binSubdirRel/dartaotruntime', '$_remoteDir/dartaotruntime');
      }
      for (final asset in [
        'kernel-service.dart.snapshot',
        'vm_platform.dill',
        'dart_runtime_service_vm.dart.snapshot',
      ]) {
        if (File('$buildDir/$asset').existsSync()) {
          hdc.send('$buildDir/$asset', '$_remoteDir/$asset');
        }
      }
      // Fixture files opened relative to cwd by runtime/bin/file_test.cc.
      for (final rel in [
        'runtime/bin/file_test.cc',
        'runtime/tests/vm/data/fixed_length_file',
      ]) {
        if (File('$sdkRoot/$rel').existsSync()) {
          final remoteFile = '$_remoteDir/$rel';
          final remoteParent = File(remoteFile).parent.path;
          hdc.shell('mkdir -p $remoteParent');
          hdc.send('$sdkRoot/$rel', remoteFile);
        }
      }
      hdc.shell(
        'chmod +x $_remoteDir/run_vm_tests $_remoteDir/dart $_remoteDir/dartvm $_remoteDir/dartaotruntime 2>/dev/null || '
        'chmod +x $_remoteDir/run_vm_tests $_remoteDir/dart',
      );
    }
  }

  List<String> listPassTests() {
    final raw = hdc.shell(
      'cd $remoteCwd && LD_LIBRARY_PATH=$_remoteDir $remoteBinDir/run_vm_tests --list',
    );
    final result = <String>[];
    for (final line in raw.split('\n')) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length >= 2 && parts[1] == 'Pass') {
        result.add(parts[0]);
      }
    }
    return result;
  }

  if (listOnly) {
    for (final t in listPassTests()) {
      stdout.writeln(t);
    }
    exit(0);
  }

  if (runCi) {
    if (!useSharedHost) {
      stderr.writeln('Error: --ci currently requires Oniro QEMU with --shared-dir.');
      exit(1);
    }
    final vmTests = listPassTests().where(RegExp(_ciVmFilter).hasMatch).toList();
    final vmRes = _runVmTests(
      hdc: hdc,
      tests: vmTests,
      remoteCwd: remoteCwd,
      remoteBinDir: remoteBinDir,
      remoteBuildDir: remoteBuildDir,
    );
    final ffiRes = await _runFfiTests(
      hdc: hdc,
      sdkRoot: sdkRoot,
      buildDir: buildDir,
      remoteBinDir: remoteBinDir,
      remoteBuildDir: remoteBuildDir,
      ffiTests: _ciFfiTests,
    );
    final ioRes = _runIoTests(
      hdc: hdc,
      remoteBinDir: remoteBinDir,
      remoteBuildDir: remoteBuildDir,
      ioTests: _ciIoTests,
    );

    final totalPassed = vmRes.passed + ffiRes.passed + ioRes.passed;
    final totalFailed = vmRes.failed + ffiRes.failed + ioRes.failed;
    stdout.writeln('');
    stdout.writeln(
      '==> CI Total: $totalPassed passed, $totalFailed failed '
      '(VM: ${vmRes.passed}/${vmRes.passed + vmRes.failed}, '
      'FFI: ${ffiRes.passed}/${ffiRes.passed + ffiRes.failed}, '
      'IO: ${ioRes.passed}/${ioRes.passed + ioRes.failed})',
    );
    exit(totalFailed > 0 ? 1 : 0);
  }

  if (runFfi) {
    if (!useSharedHost) {
      stderr.writeln('Error: --ffi currently requires Oniro QEMU with --shared-dir.');
      exit(1);
    }
    final res = await _runFfiTests(
      hdc: hdc,
      sdkRoot: sdkRoot,
      buildDir: buildDir,
      remoteBinDir: remoteBinDir,
      remoteBuildDir: remoteBuildDir,
      ffiTests: tests.isNotEmpty ? tests : _ciFfiTests,
    );
    exit(res.failed > 0 ? 1 : 0);
  }

  if (runIo) {
    if (!useSharedHost) {
      stderr.writeln('Error: --io currently requires Oniro QEMU with --shared-dir.');
      exit(1);
    }
    final res = _runIoTests(
      hdc: hdc,
      remoteBinDir: remoteBinDir,
      remoteBuildDir: remoteBuildDir,
      ioTests: tests.isNotEmpty ? tests : _ciIoTests,
    );
    exit(res.failed > 0 ? 1 : 0);
  }

  if (runSmoke) {
    stdout.writeln('==> Running dart JIT smoke test...');
    final smokeLocal = File('${Directory.systemTemp.path}/ohos_smoke_$pid.dart');
    smokeLocal.writeAsStringSync('''
import 'dart:ffi';
import 'dart:io';

void main() {
  print('OS: \${Platform.operatingSystem}');
  print('isOhos: \${Platform.isOhos}');
  print('ABI: \${Abi.current()}');
  print('processors: \${Platform.numberOfProcessors}');
  if (!Platform.isOhos) {
    stderr.writeln('FAIL: Platform.isOhos is false');
    exit(1);
  }
  print('JIT_SMOKE_OK');
}
''');
    hdc.send(smokeLocal.path, '$_remoteDir/smoke.dart');
    smokeLocal.deleteSync();
    final res = hdc.shellWithExitCode(
      'cd $remoteCwd && LD_LIBRARY_PATH=$_remoteDir $remoteBinDir/dart $_remoteDir/smoke.dart',
    );
    if (res.exitCode != 0) exit(1);
  }

  if (tests.isEmpty) {
    if (filter.isNotEmpty) {
      final re = RegExp(filter);
      tests.addAll(listPassTests().where(re.hasMatch));
    } else if (runSmoke) {
      tests.addAll([
        'GetRandomBytes',
        'DirectoryExists',
        'DirectoryCreateDelete',
        'FileLength',
        'Read',
        'DuplicateRXVirtualMemory',
      ]);
    } else {
      tests.addAll(listPassTests());
    }
  }

  if (tests.isEmpty) {
    stderr.writeln('No matching tests found.');
    exit(1);
  }

  final res = _runVmTests(
    hdc: hdc,
    tests: tests,
    remoteCwd: remoteCwd,
    remoteBinDir: remoteBinDir,
    remoteBuildDir: remoteBuildDir,
  );
  exit(res.failed > 0 ? 1 : 0);
}
