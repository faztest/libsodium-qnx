#!/bin/sh
# Upstream criterion (test/default/run.sh): exit code 0 = pass.
# Most tests also write <test>.res and self-compare vs ./<test>.exp;
# we diff that output here as a second check. sodium_utils2/3 end via
# _exit(0) in their segfault handler, so their buffered output never
# reaches .res on any platform; for those two, rc=0 is the only
# upstream-defined verdict and we report them as PASS (rc-only).
cd /data/sodium-test || exit 1
export LD_LIBRARY_PATH=/data/sodium-test
pass=0; fail=0; failed=""
for t in $(cat tests.list); do
  rm -f $t.res
  ./$t > /tmp/$t.out 2>&1; rc=$?
  if [ $rc -ne 0 ]; then
    echo "FAIL $t rc=$rc"; fail=$((fail+1)); failed="$failed $t"; continue
  fi
  case $t in
    sodium_utils2|sodium_utils3)
      echo "PASS $t (rc-only, _exit design)"; pass=$((pass+1)); continue;;
  esac
  if [ -s $t.res ]; then out=$t.res;
  elif [ -s /tmp/$t.out ]; then out=/tmp/$t.out;
  else out=/dev/null; fi
  if diff -q $out $t.exp >/dev/null 2>&1; then
    echo "PASS $t"; pass=$((pass+1))
  else
    echo "FAIL $t output-diff (channel=$out)"; fail=$((fail+1)); failed="$failed $t"
    diff $t.exp $out | head -20
  fi
done
echo "RESULT pass=$pass fail=$fail total=$((pass+fail))"
echo "FAILED:$failed"
echo "SODIUM-TESTS-DONE"
