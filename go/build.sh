#!/bin/bash
# usage: build.sh <version> <folder>   - makes the download files for every system, and their checksums
set -e
version=$1
out=$(mkdir -p "$2" && cd "$2" && pwd)
cd "$(dirname "$0")"
for target in windows/amd64 darwin/arm64 darwin/amd64 linux/amd64 linux/arm64; do
  os=${target%/*}; arch=${target#*/}
  name=$os-${arch/amd64/x64}; name=${name/darwin/macos}
  tmp=$(mktemp -d); exe=gitship; [ "$os" = windows ] && exe=gitship.exe
  CGO_ENABLED=0 GOOS=$os GOARCH=$arch go build -trimpath -ldflags="-s -w -X main.version=$version" -o "$tmp/$exe" .
  if [ "$os" = windows ]; then (cd "$tmp" && zip -q "$out/gitship-$version-$name.zip" $exe)
  else tar -C "$tmp" -czf "$out/gitship-$version-$name.tar.gz" $exe; fi
  rm -rf "$tmp"
done
cd "$out" && sha256sum gitship-* > SHA256SUMS.txt
