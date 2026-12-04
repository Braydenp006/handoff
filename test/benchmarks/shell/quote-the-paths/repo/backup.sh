#!/usr/bin/env bash
set -e

cp -r $1 $2/$(basename $1).bak
