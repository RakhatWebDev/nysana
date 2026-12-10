import 'dart:io';

/// The repository root: the nearest ancestor of the current directory that
/// holds both `packages/` and `supabase/`.
Directory findRepoRoot([Directory? start]) {
  var dir = (start ?? Directory.current).absolute;
  while (true) {
    final hasPackages = Directory('${dir.path}/packages').existsSync();
    final hasSupabase = Directory('${dir.path}/supabase').existsSync();
    if (hasPackages && hasSupabase) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('no repo root (packages/ + supabase/) above $start');
    }
    dir = parent;
  }
}

/// Directory names never descended into when scanning the repo.
const skippedDirectories = {'build', '.dart_tool', 'node_modules', '.git'};
