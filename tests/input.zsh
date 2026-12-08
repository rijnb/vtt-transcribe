#!/bin/zsh -f
# -i / --input anywhere, repeated, with options between; stray arguments; option arity; the old forms are gone.
source ${0:A:h}/lib.zsh
export FAKE_ARGV=$W/n1.argv
ran() { [[ -f $FAKE_ARGV ]]; }
argv_has() { [[ -f $FAKE_ARGV ]] && grep -qxF -- "$1" $FAKE_ARGV; }
go() { rm -f $FAKE_ARGV; $T "$@" </dev/null >out 2>&1; rc=$?; }

fresh n1a; : > a.mp3; : > b.mp3
go -i a.mp3 --no-diarize
check "-i FILE: written" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'
rm -f a.mp3.vtt; go --no-diarize -i a.mp3
check "options before -i" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'
rm -f a.mp3.vtt; go --no-diarize --input a.mp3 --force
check "--input, with an option after it" '(( rc == 0 )) && [[ -f a.mp3.vtt ]]'
rm -f a.mp3.vtt; go -i a.mp3 --no-diarize -i b.mp3
check "-i repeated, an option between: both written" '(( rc == 0 )) && [[ -f a.mp3.vtt && -f b.mp3.vtt ]] && grep -q "^\[2/2\] b.mp3" out'
rm -f -- *.vtt(N); go --no-diarize -i *.mp3
check "-i *.mp3 (the shell expands it)" '(( rc == 0 )) && [[ -f a.mp3.vtt && -f b.mp3.vtt ]]'
rm -f -- *.vtt(N); go -i a.mp3 b.mp3 --no-diarize --language nl
check "batch: the options reach WhisperX for every file" '(( rc == 0 )) && argv_has --language && argv_has nl && [[ -f a.mp3.vtt && -f b.mp3.vtt ]]'
rm -f -- *.vtt(N); : > ./-x.mp3
go --no-diarize -i ./-x.mp3
check "a file name that starts with - is given as ./-name" '(( rc == 0 )) && [[ -f -x.mp3.vtt ]]'

fresh n1b; : > a.mp3; : > b.mp3
go a.mp3
check "a bare file is a stray argument" '(( rc == 1 )) && grep -q "^${T:t}: a.mp3: put input files after -i" out && ! ran'
go -i a.mp3 --no-diarize b.mp3
check "a file after the options is a stray argument" '(( rc == 1 )) && grep -q "b.mp3: put input files after -i" out && ! ran && [[ ! -e a.mp3.vtt ]]'
go -i a.mp3 --no_align b.mp3
check "--no_align takes no value, so b.mp3 is stray" '(( rc == 1 )) && grep -q "b.mp3: put input files after -i" out'
go -i a.mp3 --no_al b.mp3
check "a prefix of a value-less flag takes no value either" '(( rc == 1 )) && grep -q "b.mp3: put input files after -i" out'
go --no-diarize
check "no input files: error" '(( rc == 1 )) && grep -q "no input files" out && ! ran'
go --no-diarize -i
check "-i without a file: error" '(( rc == 1 )) && grep -q "needs a FILE" out'
go -i --no-diarize
check "-i followed by an option: error" '(( rc == 1 )) && grep -q "needs a FILE" out'
go -i nosuch.mp3 --no-diarize
check "no such file: error" '(( rc == 1 )) && grep -q "no such file: nosuch.mp3" out && ! ran'
rm -f -- *.vtt(N)
go --no-diarize -i a.mp3 --language nl --logprob_threshold -1.0 --no_align --initial_prompt hello
check "valued options give WhisperX their value, also a negative one; --no_align takes none" '(( rc == 0 )) && argv_has nl && argv_has -1.0 && argv_has --no_align && argv_has hello && grep -qx -- "--logprob_threshold" $FAKE_ARGV'
rm -f -- *.vtt(N)
go --no-diarize -i a.mp3 --language=nl
check "--option=value form takes no extra argument" '(( rc == 0 )) && argv_has --language=nl'
$T --no-diarize stray -h >out 2>&1; rc=$?
check "-h anywhere shows the help, even after a stray argument" '(( rc == 0 )) && grep -q "^Usage:" out'
$T -i a.mp3 --help >out 2>&1; rc=$?
check "--help after -i shows the help" '(( rc == 0 )) && grep -q "^Usage:" out'
$T >out 2>&1; rc=$?
check "no arguments shows the help" '(( rc == 0 )) && grep -q "^Usage:" out'

# the old forms are gone: the files are strays, and the options are WhisperX's, which refuses them
if real_py_or_skip "old --speakers-* options"; then
  export PATH=$STUBS/real-argparse:/usr/bin:/bin FAKE_VTT=$TESTS/fixtures/ext.vtt
  fresh n1old; : > a.mp3
  for old in --speakers-extract --speakers-merge --speakers-keep; do
    rm -f a.mp3.vtt; $T -i a.mp3 $old </dev/null >out 2>&1; rc=$?
    check "old option $old is refused (WhisperX does not know it)" '(( rc == 1 )) && [[ ! -e a.mp3.vtt ]]'
  done
fi
