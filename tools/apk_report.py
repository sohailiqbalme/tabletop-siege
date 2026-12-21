"""Compare split Flutter APKs with an optional same-toolchain baseline."""
import argparse
import pathlib
import zipfile

parser = argparse.ArgumentParser()
parser.add_argument('directory', type=pathlib.Path, nargs='?',
                    default=pathlib.Path('build/app/outputs/flutter-apk'))
parser.add_argument('--baseline', type=pathlib.Path)
args = parser.parse_args()
failed = False
for abi in ('armeabi-v7a', 'arm64-v8a', 'x86_64'):
    apk = args.directory / f'app-{abi}-release.apk'
    if not apk.is_file():
        print('BLOCKED missing', apk)
        failed = True
        continue
    size = apk.stat().st_size
    delta = ''
    if args.baseline:
        delta = f' delta {size - (args.baseline / apk.name).stat().st_size:+} bytes'
    print(apk, f'{size} bytes {size / 1_000_000:.6f} MB{delta}')
    if size >= 40_000_000:
        failed = True
        with zipfile.ZipFile(apk) as archive:
            for entry in sorted(archive.infolist(), key=lambda e: -e.compress_size)[:10]:
                print(entry.compress_size, entry.filename)
raise SystemExit(int(failed))
