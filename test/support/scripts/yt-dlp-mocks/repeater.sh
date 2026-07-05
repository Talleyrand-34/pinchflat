#!/bin/bash

# If asked to emit progress (download dashboard), print a few machine-readable progress lines to
# stdout first. Only captured when the caller uses the progress-forwarding wrapper; harmless
# otherwise (normal wrapper sends stdout to /dev/null).
for arg in "$@"; do
  if [ "$arg" == "--progress" ]; then
    printf 'PFPROG| 25.0%%|1.00MiB/s|00:03\n'
    printf 'PFPROG| 75.0%%|1.00MiB/s|00:01\n'
    printf 'PFPROG|100.0%%|1.00MiB/s|00:00\n'
    break
  fi
done

# Args come in the format of "<unknown number of args> --print-to-file <output template> <file location> <unknown number of args>".
# I need to extract <file location> and write all args to it.

# Extract the file location (in an unknown position BUT it's 2 args after --print-to-file).
for ((i = 1; i <= $#; i++)); do
  if [ "${!i}" == "--print-to-file" ]; then
    # Extract the file location.
    file_location="${@:i+2:1}"
    break
  fi
done

if [ "${!i}" == "--print-to-file" ]; then
  # Write all args to the file
  echo "$@" >"$file_location"
else
  echo "$@"
fi
