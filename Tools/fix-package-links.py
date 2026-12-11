#!/usr/bin/env python3
"""Keep XcodeGen's local Swift package links explicit and reproducible."""
from pathlib import Path
import re
root = Path(__file__).resolve().parent.parent
project = root / 'StillReader.xcodeproj/project.pbxproj'
text = project.read_text()
ref = re.search(r'(\w+) /\* XCLocalSwiftPackageReference', text).group(1)
pattern = r'([A-F0-9]+ /\* [^\n]+ \*/ = \{\n\s*isa = XCSwiftPackageProductDependency;)(.*?\n\s*\};)'
def fix(match):
    if re.search(r'\bpackage\s*=', match[2]): return match[0]
    return match[1] + '\n\t\t\tpackage = ' + ref + ';' + match[2]
project.write_text(re.sub(pattern, fix, text, flags=re.S))
workspace = root / 'StillReader.xcworkspace'
workspace.mkdir(exist_ok=True)
(workspace / 'contents.xcworkspacedata').write_text('''<?xml version="1.0" encoding="UTF-8"?>
<Workspace version="1.0">
  <FileRef location="group:StillReader.xcodeproj"></FileRef>
  <FileRef location="group:Packages/ReadingKit"></FileRef>
</Workspace>
''')
