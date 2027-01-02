node -e "
const fs=require('fs');let J={};for(const k of ['home','lot','reach','front'])J[k]=JSON.parse(fs.readFileSync('r/'+k+'.json'));
fs.writeFileSync('m.html',fs.readFileSync('mock.html','utf8').replace('<script>','<script>window.JJ='+JSON.stringify(J)+';'))"
mkdir -p out; C="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
one(){ "$C" --headless=new --user-data-dir="$PWD/chrome/$1" --hide-scrollbars --allow-file-access-from-files --window-size=$2,$3 --force-device-scale-factor=$4 --virtual-time-budget=12000 --screenshot="$PWD/$5" "file://$PWD/$6" >/dev/null 2>&1; }
for g in "A1 A2 A3" "B1 B2 B3" "C1 C2 C3"; do for k in $g; do one $k 402 874 3 out/$k.png "m.html#$k" & done; wait; done
for g in A B C; do echo "<body style='margin:0;display:flex;gap:10px;background:#888'><img src=../out/${g}1.png width=520><img src=../out/${g}2.png width=520><img src=../out/${g}3.png width=520>" > v/$g.html; one $g 1580 1131 1 v/$g.png v/$g.html & done; wait; sips -g pixelWidth -g pixelHeight out/*.png | paste - - - | awk '{print $1,$3,$5}'
