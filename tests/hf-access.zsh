#!/bin/zsh -f
# The model check names the --diarize_model in use, in every argparse form, for a local path too.
source ${0:A:h}/lib.zsh
export PATH=$STUBS/hf-code:$STUBS/default:/usr/bin:/bin FAKE_HFCODE_LOG=$W/hf-code.log
fresh f1; : > a.mp3; mkdir localmodel
last() { cat $FAKE_HFCODE_LOG; }
try() { local name=$1 want=$2; shift 2; rm -f a.mp3.vtt $FAKE_HFCODE_LOG; $T -s none -i a.mp3 "$@" > out 2>&1; rc=$?
  check "$name" "$want"; }
try "space form, 3.1"     '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_model pyannote/speaker-diarization-3.1
try "= form"              '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_model=pyannote/speaker-diarization-3.1
try "abbrev --diarize_"   '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_ pyannote/speaker-diarization-3.1
try "abbrev =, last wins" '(( rc == 0 )) && [[ $(last) == *diarization-3.1* ]]' --diarize_model x/y --diarize_mo=pyannote/speaker-diarization-3.1
try "default community-1" '(( rc == 1 )) && [[ $(last) == *community-1* ]] && grep -q "no access to pyannote/speaker-diarization-community-1;" out'
try "other model named"   '(( rc == 1 )) && grep -q "no access to x/y;" out' --diarize_model x/y
try "local path checked"  '(( rc == 0 )) && [[ $(last) == *localmodel* ]]' --diarize_model localmodel
try "hosted model refused" '(( rc == 1 )) && grep -q "x/hosted runs on pyannoteAI.s servers, which would upload the audio" out' --diarize_model x/hosted
try "quote stays a string" '(( rc == 1 ))' --diarize_model "a'b\\c"
/usr/bin/python3 -c 'import ast, sys; c = [n for n in ast.walk(ast.parse(sys.argv[1])) if isinstance(n, ast.Call) and getattr(n.func, "id", "") == "auth_check"][0]; a = [n for n in ast.walk(ast.parse(sys.argv[1])) if isinstance(n, ast.Assign) and getattr(n.targets[0], "id", "") == "m"][0]; assert a.value.value == sys.argv[2] and c.args[0].id == "m"' "$(last)" "a'b\\c" && print "PASS quoted name parses back unchanged" || print "FAIL quoted name parses back unchanged"
