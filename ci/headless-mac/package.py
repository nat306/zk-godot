"""ZKG-80: package.py <bundle-libraries.py> <Binary> <Zielordner>; kopiert das Binary samt Nicht-System-Bibliotheken."""
import importlib.util
import sys
from pathlib import Path

script, binary, target = map(Path, sys.argv[1:4])
spec = importlib.util.spec_from_file_location('bundle_libraries', script)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
module.bundle([(binary, target / 'spring-headless')], target / 'lib', 'arm64')
