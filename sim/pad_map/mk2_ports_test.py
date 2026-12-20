#!/usr/bin/env python3
"""Bit-exact check of pad_map's MK layout against MAME's INPUT_PORTS(mk2).

    python3 sim/pad_map/mk2_ports_test.py [path/to/midtunit.cpp]

Parses IN0 / IN1 / IN2 of INPUT_PORTS_START( mk2 ) in MAME's midtunit.cpp,
runs src/fpga/core/pad_map.sv (layout 0) in Icarus Verilog with every Pocket
button and interact switch pressed alone (and with players swapped), and
checks that the board sees, as core_top wires it (midway_tunit in0 = pad
in0_n, in1 = pad in2_n, in2 = pad in1_n), exactly the one MAME bit of the
function the button is documented for, active low, and every other bit idle.
It also checks the DIP menu (dist/Cores/EmDav.MK2/interact.json, made by
gen_pocket_package.py) against MAME's DSW: the default word, and that every
option's XOR word gives exactly MAME's setting of that switch.
"""
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
MAME = sys.argv[1] if len(sys.argv) > 1 else '/tmp/mame/src/mame/williams/midtunit.cpp'

# Pocket key bits (cont*_key)
K = {'up': 0, 'down': 1, 'left': 2, 'right': 3, 'A': 4, 'B': 5, 'X': 6, 'Y': 7,
     'L1': 8, 'R1': 9, 'select': 14, 'start': 15}

# Pocket control -> MAME function (port bit description), per player
PAD = {'up': 'JOYSTICK_UP', 'down': 'JOYSTICK_DOWN', 'left': 'JOYSTICK_LEFT', 'right': 'JOYSTICK_RIGHT',
       'Y': 'High Punch', 'B': 'Low Punch', 'X': 'High Kick', 'A': 'Low Kick',
       'R1': 'Block', 'L1': 'Block 2', 'start': 'START', 'select': 'COIN'}
SWITCH = {'test_sw': 'SERVICE_PORT', 'svc_sw': 'SERVICE1', 'tilt_sw': 'TILT'}


def mame_ports():
    src = open(MAME).read()
    body = re.search(r'INPUT_PORTS_START\( mk2 \)(.*?)INPUT_PORTS_END', src, re.S).group(1)
    ports, cur = {}, None
    for line in body.splitlines():
        line = line.split('//')[0]
        m = re.search(r'PORT_START\("(\w+)"\)', line)
        if m:
            cur = m.group(1)
            ports[cur] = {}
            continue
        if cur not in ('IN0', 'IN1', 'IN2'):
            continue
        m = re.search(r'PORT_SERVICE\(\s*(0x[0-9a-f]+),\s*IP_ACTIVE_LOW', line, re.I)
        if m:
            ports[cur][int(m.group(1), 16)] = 'SERVICE_PORT'
            continue
        m = re.search(r'PORT_BIT\(\s*(0x[0-9a-f]+),\s*IP_ACTIVE_LOW,\s*IPT_(\w+)\s*\)(.*)', line, re.I)
        if not m:
            continue
        mask, ipt, rest = int(m.group(1), 16), m.group(2), m.group(3)
        name = re.search(r'PORT_NAME\("([^"]+)"\)', rest)
        player = re.search(r'PORT_PLAYER\((\d)\)', rest)
        if ipt == 'UNUSED' or ipt.startswith('VOLUME'):
            fn = None                                    # idle
        elif name:
            fn = name.group(1)                           # "P1 High Punch"
        elif ipt.startswith('JOYSTICK'):
            fn = 'P%s %s' % (player.group(1), ipt)
        elif re.match(r'(COIN|START)(\d)', ipt):
            mm = re.match(r'(COIN|START)(\d)', ipt)
            fn = 'P%s %s' % (mm.group(2), mm.group(1))
        else:
            fn = ipt                                     # TILT, SERVICE1
        ports[cur][mask] = fn
    func = {}
    for port, bits in ports.items():
        for mask, fn in bits.items():
            if fn:
                assert bin(mask).count('1') == 1, (port, hex(mask), fn)
                func[fn] = (port, mask)
    return func


TB = r'''
`timescale 1ns/1ps
module tb;
reg clk = 0;
reg [31:0] c1 = 0, c2 = 0, c3 = 0, c4 = 0;
reg swap = 0, test_sw = 0, svc_sw = 0, tilt_sw = 0;
wire [15:0] in0_n, in1_n, in2_n;
pad_map dut (.clk(clk), .cont1_key(c1), .cont2_key(c2), .cont3_key(c3), .cont4_key(c4),
    .layout(2'd0), .swap(swap), .test_sw(test_sw), .svc_sw(svc_sw), .tilt_sw(tilt_sw),
    .in0_n(in0_n), .in1_n(in1_n), .in2_n(in2_n));
always #5 clk = ~clk;
integer i, f;
reg [31:0] v;
initial begin
    f = $fopen("vec.txt", "r");
    while (!$feof(f)) begin
        if ($fscanf(f, "%h %h %h\n", c1, c2, v) == 3) begin
            {swap, test_sw, svc_sw, tilt_sw} = v[3:0];
            repeat (6) @(posedge clk);
            // as core_top wires midway_tunit: IN0 = in0_n, IN1 = in2_n, IN2 = in1_n
            $display("%h %h %h", in0_n, in2_n, in1_n);
        end
    end
    $finish;
end
endmodule
'''


def check_dips():
    src = open(MAME).read()
    body = re.search(r'INPUT_PORTS_START\( mk2 \)(.*?)INPUT_PORTS_END', src, re.S).group(1)
    dips, cur, default = {}, None, 0
    for line in body.split('PORT_START("DSW")')[1].splitlines():
        m = re.search(r'PORT_DIPNAME\(\s*(0x\w+),\s*(0x\w+),\s*(?:"([^"]+)"|DEF_STR\(\s*(\w+)\s*\))', line)
        if m:
            cur = m.group(3) or m.group(4)
            default |= int(m.group(2), 16)
            dips[cur] = (int(m.group(1), 16), {})
            continue
        m = re.search(r'PORT_DIPSETTING\(\s*(0x\w+),\s*(?:"([^"]+)"|DEF_STR\(\s*(\w+)\s*\))', line)
        if m:
            dips[cur][1][m.group(2) or m.group(3)] = int(m.group(1), 16)
    sys.path.insert(0, os.path.join(REPO, 'src', 'tools'))
    import gen_pocket_package as g
    bad = 0
    if g.DSW_DEFAULT != default:
        print('FAIL DSW default %04X, MAME %04X' % (g.DSW_DEFAULT, default))
        bad += 1
    for v in g.interact_json()['interact']['variables']:
        if v['id'] < 0x100:
            continue
        mask, sets = dips[v['name']]
        for o in v['options']:
            d = default ^ int(o['value'], 16)
            if (d & ~mask) != (default & ~mask) or sets.get(o['name']) != (d & mask):
                print('FAIL DIP %s / %s: DSW %04X' % (v['name'], o['name'], d))
                bad += 1
        print('ok   DIP %-18s %2d of MAME\'s %2d settings' % (v['name'], len(v['options']), len(sets)))
    print('DSW default %04X (MAME %04X); DIP failures %d' % (g.DSW_DEFAULT, default, bad))
    return bad


def main():
    func = mame_ports()
    cases = [('idle', 0, 0, 0, {})]
    for player in (1, 2):
        for key, fn in PAD.items():
            if fn in ('START', 'COIN'):
                mf = 'P%d %s' % (player, fn)
            elif fn.startswith('JOYSTICK'):
                mf = 'P%d %s' % (player, fn)
            else:
                mf = 'P%d %s' % (player, fn)
            bit = 1 << K[key]
            for swap in (0, 1):
                pad = player if not swap else 3 - player       # physical pad
                c1 = bit if pad == 1 else 0
                c2 = bit if pad == 2 else 0
                cases.append(('pad%d %s swap=%d -> %s' % (pad, key, swap, mf), c1, c2, swap << 3, {mf}))
    for i, (sw, mf) in enumerate(SWITCH.items()):
        cases.append(('%s -> %s' % (sw, mf), 0, 0, 1 << (2 - i), {mf}))
    with tempfile.TemporaryDirectory() as d:
        with open(os.path.join(d, 'vec.txt'), 'w') as f:
            for _, c1, c2, v, _ in cases:
                f.write('%08x %08x %08x\n' % (c1 | 0x10000000, c2 | 0x10000000, v))
        with open(os.path.join(d, 'tb.v'), 'w') as f:
            f.write(TB)
        subprocess.check_call(['iverilog', '-g2012', '-o', os.path.join(d, 'a.out'), os.path.join(d, 'tb.v'),
                               os.path.join(REPO, 'src', 'fpga', 'core', 'pad_map.sv')])
        out = subprocess.check_output(['vvp', '-n', 'a.out'], cwd=d).decode().split('\n')
    res = [tuple(int(x, 16) for x in l.split()) for l in out if re.match(r'^[0-9a-f]{4} [0-9a-f]{4} [0-9a-f]{4}$', l)]
    assert len(res) == len(cases), (len(res), len(cases))
    names = ['IN0', 'IN1', 'IN2']
    bad = 0
    for (desc, _, _, _, fns), got in zip(cases, res):
        want = [0xFFFF, 0xFFFF, 0xFFFF]
        for fn in fns:
            if fn not in func:
                print('FAIL %s: MAME mk2 has no %r' % (desc, fn))
                bad += 1
                continue
            port, mask = func[fn]
            want[names.index(port)] &= ~mask
        ok = list(got) == want
        bad += not ok
        print('%s %-48s IN0 %04X IN1 %04X IN2 %04X%s' % ('ok  ' if ok else 'FAIL', desc, got[0], got[1], got[2],
              '' if ok else '  want %04X %04X %04X' % tuple(want)))
    # every MAME function is reachable
    covered = set().union(*(c[4] for c in cases))
    missing = sorted(set(func) - covered)
    print('MAME mk2 functions without a Pocket control:', ', '.join(missing) or 'none')
    print('%d cases, %d failures' % (len(cases), bad))
    bad += check_dips()
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
