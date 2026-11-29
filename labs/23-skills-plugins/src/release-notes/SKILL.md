---
name: release-notes
description: Group a list of conventional commit subjects into release notes with Added, Fixed, and Changed sections. Use this skill whenever the user supplies raw commit subjects and wants them turned into release notes.
---
# Release notes

Turn raw commit subjects into release notes grouped by change type.

## Instructions

1. Ask the user for the commit subjects if they have not supplied them. One subject per line.
2. Write the subjects to `commits.txt` in your working directory with the `write_file` tool.
3. Run `bash /skills/release-notes/scripts/group.sh commits.txt` with the `bash` tool.
4. Return the script's output unchanged. Do not re-order or re-word the entries.

## Notes

- The script reads conventional commit prefixes: `feat:` becomes Added, `fix:` becomes Fixed, and everything else becomes Changed.
- A section with no entries is omitted.
