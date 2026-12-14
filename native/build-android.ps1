# Builds libmihrab_native.so (Rust core + C ABI for Dart FFI) for arm64-v8a and armeabi-v7a and installs it
# into the Flutter app's jniLibs. Same NDK, API level and 16 KB page alignment as mihrab-phone/src/rust-bridge.
param([string]$Ndk = $env:ANDROID_NDK_HOME)
$ErrorActionPreference = 'Stop'
if (-not $Ndk) { $Ndk = Join-Path $env:LOCALAPPDATA 'Android/Sdk/ndk/27.2.12479018' }
$bin = Join-Path $Ndk 'toolchains/llvm/prebuilt/windows-x86_64/bin'
if (-not (Test-Path -LiteralPath $bin)) { throw 'Set ANDROID_NDK_HOME to an installed Android NDK.' }
$cargo = Join-Path $env:USERPROFILE '.cargo/bin/cargo.exe'
if (-not $env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR = Join-Path $env:USERPROFILE '.cargo/mihrab-native-target' }
$manifest = Join-Path $PSScriptRoot 'Cargo.toml'
$jniRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../android/app/src/main/jniLibs'))
$rows = @(
  @{ Target = 'aarch64-linux-android'; Abi = 'arm64-v8a'; Compiler = 'aarch64-linux-android24-clang.cmd' },
  @{ Target = 'armv7-linux-androideabi'; Abi = 'armeabi-v7a'; Compiler = 'armv7a-linux-androideabi24-clang.cmd' }
)
foreach ($row in $rows) {
  $key = $row.Target.ToUpper().Replace('-', '_')
  Set-Item "Env:CARGO_TARGET_${key}_LINKER" (Join-Path $bin $row.Compiler)
  Set-Item "Env:CARGO_TARGET_${key}_RUSTFLAGS" '-C link-arg=-Wl,-z,max-page-size=16384'
  & $cargo build --manifest-path $manifest --release --offline --target $row.Target --quiet
  if ($LASTEXITCODE -ne 0) { throw "Rust build failed: $($row.Target)" }
}
foreach ($row in $rows) {
  $source = Join-Path $env:CARGO_TARGET_DIR "$($row.Target)/release/libmihrab_native.so"
  $dest = Join-Path $jniRoot $row.Abi
  New-Item -ItemType Directory -Path $dest -Force | Out-Null
  Copy-Item -LiteralPath $source -Destination (Join-Path $dest 'libmihrab_native.so') -Force
  '{0,-12} {1,8:N0} bytes' -f $row.Abi, (Get-Item (Join-Path $dest 'libmihrab_native.so')).Length
}
