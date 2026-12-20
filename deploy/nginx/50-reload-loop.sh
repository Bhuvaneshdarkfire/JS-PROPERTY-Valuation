#!/bin/sh
# Pick up renewed certificates without downtime.
( while :; do sleep 6h; nginx -s reload; done ) &
