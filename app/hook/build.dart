import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

/// Compiles the Rust core for the tests, or when the app is built for a computer. The web version
/// uses the same core as WebAssembly, that one comes from `build.sh`.
void main(List<String> arguments) async {
  await build(arguments, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final system = input.config.code.targetOS;
    final chip = input.config.code.targetArchitecture;
    final target = switch ((system, chip)) {
      (OS.linux, Architecture.x64) => 'x86_64-unknown-linux-gnu',
      (OS.linux, Architecture.arm64) => 'aarch64-unknown-linux-gnu',
      (OS.macOS, Architecture.x64) => 'x86_64-apple-darwin',
      (OS.macOS, Architecture.arm64) => 'aarch64-apple-darwin',
      (OS.windows, Architecture.x64) => 'x86_64-pc-windows-msvc',
      _ => throw UnsupportedError('Nobody has tried $system on $chip yet.'),
    };

    final project = input.packageRoot.resolve('../');
    final folder = input.outputDirectoryShared.resolve('rust/');
    final result = await Process.run('cargo', [
      'build',
      '--release',
      '--locked',
      '--package=mergeboard-core',
      '--target=$target',
      '--target-dir=${folder.toFilePath()}',
    ], workingDirectory: project.toFilePath());
    if (result.exitCode != 0) throw StateError('Cargo could not build the core.\n${result.stderr}');

    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'core/core_native.dart',
        linkMode: DynamicLoadingBundled(),
        file: folder.resolve('$target/release/${system.dylibFileName('mergeboard_core')}'),
      ),
    );
    final sources = Directory.fromUri(project.resolve('core/src/')).listSync();
    output.dependencies.addAll([
      project.resolve('Cargo.lock'),
      project.resolve('core/Cargo.toml'),
      for (final file in sources) file.uri,
    ]);
  });
}
