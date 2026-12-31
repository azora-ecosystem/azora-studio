"""Adjust CRT calls for the Windows LLP64 ABI, as in Engine build-vulkan.sh."""
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_bytes()
for symbol in (b"ftell", b"fseek", b"mkdir"):
    source = source.replace(b"@" + symbol + b"(", b"@az_" + symbol + b"(")
Path(sys.argv[2]).write_bytes(source)
