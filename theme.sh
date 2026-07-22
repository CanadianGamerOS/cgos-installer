# shellcheck shell=bash
# theme.sh
if [[ ${TERM:-} == linux ]]; then
  BLUE_HI=12; BLUE=12; BLUE_MID=4; BLUE_LO=4
  TEXT=15; MUTED=255; DANGER=9; 
else
  BLUE_HI='#A9B8FF'; BLUE='#728BFE'
  BLUE_MID='#4C63D9'; BLUE_LO='#2E3A8C'
  TEXT='#E6E6E6'; MUTED='#eeeeee'; DANGER='#FE7176'
fi
