#!/usr/bin/env dart
// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

/// Cross-compile the standalone Dart SDK / VM for OpenHarmony (OHOS).
///
/// Prerequisites:
///   - `gclient sync` has been run for this checkout (buildtools/ & third_party/ present)
///   - OpenHarmony NDK installed (auto-detected from DevEco Studio on macOS,
///     or via OHOS_NDK_HOME / --ndk)
///
/// Examples:
///   dart tools/build_ohos.dart
///   dart tools/build_ohos.dart --arch=arm64 --mode=debug runtime
///   dart tools/build_ohos.dart --arch=arm64 --mode=debug --compdb
///   dart tools/build_ohos.dart --arch=x64 --mode=release runtime_precompiled
library;

import 'dart:io';

import 'package:args/args.dart';

const _devEcoNdkMac =
    '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/native';

ArgParser _buildParser() => ArgParser()
  ..addOption(
    'arch',
    abbr: 'a',
    defaultsTo: 'arm64',
    allowed: ['arm64', 'arm64c', 'x64', 'x64c', 'arm', 'ia32'],
    help: 'Target architecture.',
  )
  ..addOption(
    'mode',
    abbr: 'm',
    defaultsTo: 'release',
    allowed: ['debug', 'release', 'product'],
    help: 'Build mode.',
  )
  ..addOption(
    'ndk',
    help: 'Path to OpenHarmony native NDK (overrides OHOS_NDK_HOME).',
  )
  ..addFlag(
    'gn-only',
    negatable: false,
    help: 'Generate GN/Ninja files only (skip building).',
  )
  ..addFlag(
    'compdb',
    negatable: false,
    help: 'Generate pure-OHOS compile_commands.json via GN (for clangd).',
  )
  ..addFlag(
    'help',
    abbr: 'h',
    negatable: false,
    help: 'Show this help message.',
  );

void _usage(ArgParser parser) {
  stdout.writeln('Usage: dart tools/build_ohos.dart [options] [targets...]\n');
  stdout.writeln(parser.usage);
  stdout.writeln(
    '\nDefault target: runtime\n'
    'Other useful targets: runtime_precompiled, dartaotruntime, run_vm_tests, create_sdk',
  );
}

Future<int> _run(
  String executable,
  List<String> args, {
  required String workingDirectory,
  required Map<String, String> environment,
}) async {
  final process = await Process.start(
    executable,
    args,
    workingDirectory: workingDirectory,
    environment: environment,
    mode: ProcessStartMode.inheritStdio,
  );
  return process.exitCode;
}

String _resolveOutDir(String sdkRoot, String mode, String arch) {
  final result = Process.runSync(
    'python3',
    [
      '-c',
      "import sys; sys.path.insert(0, 'tools'); import utils; "
          "print(utils.GetBuildRoot(utils.GuessOS(), '$mode', '$arch', 'ohos', 'none'))",
    ],
    workingDirectory: sdkRoot,
  );
  if (result.exitCode != 0) {
    stderr.writeln('Error resolving output directory: ${result.stderr}');
    exit(result.exitCode);
  }
  return (result.stdout as String).trim();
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

  final arch = args.option('arch')!;
  final mode = args.option('mode')!;
  final gnOnly = args.flag('gn-only');
  final genCompdb = args.flag('compdb');
  var ohosNdk = args.option('ndk') ?? Platform.environment['OHOS_NDK_HOME'] ?? '';
  final targets = args.rest.isEmpty ? ['runtime'] : args.rest;

  if (ohosNdk.isEmpty && Platform.isMacOS && Directory(_devEcoNdkMac).existsSync()) {
    ohosNdk = _devEcoNdkMac;
  }

  if (ohosNdk.isEmpty ||
      !Directory('$ohosNdk/sysroot').existsSync() ||
      !Directory('$ohosNdk/llvm').existsSync()) {
    stderr.writeln("Error: OpenHarmony NDK not found or incomplete at '$ohosNdk'.");
    stderr.writeln(
      'Set OHOS_NDK_HOME or pass --ndk=/path/to/openharmony/native '
      '(containing llvm/ and sysroot/).',
    );
    exit(1);
  }

  if (!Directory('$sdkRoot/buildtools').existsSync()) {
    stderr.writeln("Error: '$sdkRoot/buildtools' not found. Run 'gclient sync' first.");
    exit(1);
  }

  final env = Map<String, String>.from(Platform.environment)
    ..['OHOS_NDK_HOME'] = ohosNdk;

  stdout.writeln('==> Cross-compiling Dart for OHOS');
  stdout.writeln('    SDK root : $sdkRoot');
  stdout.writeln('    OHOS NDK : $ohosNdk');
  stdout.writeln('    Arch     : $arch');
  stdout.writeln('    Mode     : $mode');
  stdout.writeln('    Targets  : ${targets.join(' ')}');

  if (genCompdb) {
    var code = await _run(
      'python3',
      [
        'tools/gn.py',
        '--os=ohos',
        '--arch=$arch',
        '--mode=$mode',
        '--no-verify-sdk-hash',
      ],
      workingDirectory: sdkRoot,
      environment: env,
    );
    if (code != 0) exit(code);

    final outDir = _resolveOutDir(sdkRoot, mode, arch);
    final targetCpu = arch.endsWith('c') ? arch.substring(0, arch.length - 1) : arch;
    final toolchain = '//build/toolchain/ohos:clang_$targetCpu';
    stdout.writeln('==> Exporting pure-OHOS $outDir/compile_commands.json via GN...');

    code = await _run(
      '$sdkRoot/buildtools/gn',
      [
        'gen',
        outDir,
        '--add-export-compile-commands=//runtime:libdart_jit($toolchain)',
        '--add-export-compile-commands=//runtime/bin:standalone_dart_io($toolchain)',
        '--add-export-compile-commands=//runtime/bin:libdart_builtin($toolchain)',
        '--add-export-compile-commands=//runtime/bin:run_vm_tests_set($toolchain)',
      ],
      workingDirectory: sdkRoot,
      environment: env,
    );
    if (code != 0) exit(code);

    final linkPath = '$sdkRoot/compile_commands.json';
    final targetPath = '$sdkRoot/$outDir/compile_commands.json';
    final link = Link(linkPath);
    if (link.existsSync() || File(linkPath).existsSync()) {
      FileSystemEntity.typeSync(linkPath, followLinks: false) ==
              FileSystemEntityType.link
          ? link.deleteSync()
          : File(linkPath).deleteSync();
    }
    link.createSync(targetPath);
    exit(0);
  }

  if (gnOnly) {
    final code = await _run(
      'python3',
      [
        'tools/gn.py',
        '--os=ohos',
        '--arch=$arch',
        '--mode=$mode',
        '--no-verify-sdk-hash',
      ],
      workingDirectory: sdkRoot,
      environment: env,
    );
    exit(code);
  }

  final code = await _run(
    'python3',
    [
      'tools/build.py',
      '--os=ohos',
      '--arch=$arch',
      '--mode=$mode',
      '--no-verify-sdk-hash',
      ...targets,
    ],
    workingDirectory: sdkRoot,
    environment: env,
  );
  exit(code);
}
