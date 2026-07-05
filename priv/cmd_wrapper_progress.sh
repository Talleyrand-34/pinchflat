#!/usr/bin/env bash

# Like cmd_wrapper.sh (kills the wrapped program when stdin closes, eg: on job
# cancellation) but does NOT silence the program's stdout/stderr. This lets a
# caller capture streamed output (eg: yt-dlp download progress) live via the
# wrapper's stdout. The command's actual result is written elsewhere (--print-to-file),
# so forwarding stdout here only surfaces progress/log lines.

# Start the program in the background, inheriting our stdout/stderr
exec "$@" &
pid1=$!

# Read from stdin in the background and
# kill running program when stdin closes
exec 0<&0 $(
  while read; do :; done
  kill -KILL $pid1
) &
pid2=$!

# Clean up
wait $pid1
ret=$?
kill -KILL $pid2
exit $ret
