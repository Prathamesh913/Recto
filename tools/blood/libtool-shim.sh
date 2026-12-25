#!/bin/sh
# Apple-compatible `libtool -static` shim for building Blood Apple static
# libraries on a Linux host. Blood invokes `/usr/bin/libtool` with the same
# flags macOS uses; GNU libtool does not understand `-static`. Translate that
# invocation into `llvm-ar --format=darwin`, which writes the BSD archive and
# symbol table Apple's linker expects.
set -eu

out=""
filelist=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -filelist)
      filelist="$2"
      shift 2
      ;;
    -o)
      out="$2"
      shift 2
      ;;
    -static|-D|-no_warning_for_no_symbols)
      shift
      ;;
    *)
      shift
      ;;
  esac
done

if [ -z "$out" ] || [ -z "$filelist" ]; then
  echo "libtool-shim: expected -filelist FILE and -o OUTPUT" >&2
  exit 1
fi

rm -f "$out"
llvm-ar --format=darwin rc "$out" $(cat "$filelist")
llvm-ar --format=darwin s "$out"
