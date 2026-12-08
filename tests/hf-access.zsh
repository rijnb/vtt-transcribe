#!/bin/zsh -f
# The access check names the --diarize_model in use, in every argparse form; a local path skips it.
source ${0:A:h}/lib.zsh
export PATH=$STUBS/hf-code:$STUBS/default:/usr/bin:/bin FAKE_HFCODE_LOG=$W/hf-code.log
fresh f1; : > a.mp3; mkdir localmodel
last() { cat $FAKE_HFCODE_LOG; }
try() { local name=$1 want=$2; shift 2; rm -f a.mp3.vtt $FAKE_HFCODE_LOG; $T -i a.mp3 "$@" > out 2>&1; rc=$?
  check "$name" "$want"; }
try "space form, 3.1"     '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_model pyannote/speaker-diarization-3.1
try "= form"              '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_model=pyannote/speaker-diarization-3.1
try "abbrev --diarize_"   '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_ pyannote/speaker-diarization-3.1
try "abbrev =, last wins" '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_model x/y --diarize_mo=pyannote/speaker-diarization-3.1
try "default community-1" '(( rc == 1 )) && [[ $(last) == *community-1* ]] && grep -q "no access to pyannote/speaker-diarization-community-1;" out'
try "other model named"   '(( rc == 1 )) && grep -q "no access to x/y;" out' --diarize_model x/y
try "local path skips"    '(( rc == 0 )) && [[ ! -e $FAKE_HFCODE_LOG ]]' --diarize_model localmodel
try "quote stays a string" '(( rc == 1 ))' --diarize_model "a'b\\c"
/usr/bin/python3 -c 'import ast, sys; c = [n for n in ast.walk(ast.parse(sys.argv[1])) if isinstance(n, ast.Call) and getattr(n.func, "id", "") == "auth_check"][0]; assert c.args[0].value == sys.argv[2]' "$(last)" "a'b\\c" && print "PASS quoted name parses back unchanged" || print "FAIL quoted name parses back unchanged"
