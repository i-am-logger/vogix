#!/bin/sh
# A test stand-in for the vogix trampoline: drops the trampoline argument
# and runs the program, without touching the signal mask.
shift
exec "$@"
