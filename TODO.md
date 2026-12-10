# TODO

- Use a consistent base directory and file path format across all checks.
- Resolve Hiera data paths against the Hiera configuration instead of matching directory names in file paths.
- Make manifest and template reference searches use the explicit environment root.
- Remove the Hiera-specific path and working directory handling from the CLI once checks support the same convention.
- Cover relative and absolute paths in regression tests for all checks.
- Validate the supported paths for functions and types and extend them if needed.
