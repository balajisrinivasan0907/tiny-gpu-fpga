; Dodge game. Button 0 = right, button 1 = left
; r1 player x   r2 block x   r3 block y   r4 speed   r5 score   r6 random
        LDI   r6, 37
start:  LDI   r1, 140
        LDI   r4, 3
        LDI   r5, 0

newblk: ADDI  r6, r6, 97        ; next block position, 0 to 295
        LDI   r9, 296
        BLT   r6, r9, inside
        SUB   r6, r6, r9
inside: ADD   r2, r6, r0
        LDI   r3, 0

loop:   BTN   r7, 1             ; move right
        BEQ   r7, r0, noright
        LDI   r9, 280
        BEQ   r1, r9, noright
        ADDI  r1, r1, 4
noright: BTN  r7, 2             ; move left
        BEQ   r7, r0, noleft
        BEQ   r1, r0, noleft
        ADDI  r1, r1, -4
noleft: ADD   r3, r3, r4        ; block falls

        ADDI  r10, r3, 23       ; does the block touch the player?
        LDI   r9, 215
        BLT   r10, r9, draw
        LDI   r9, 230
        BLT   r9, r3, nohit
        ADDI  r10, r2, 23
        BLT   r10, r1, nohit
        ADDI  r10, r1, 39
        BLT   r10, r2, nohit

        LDI   r14, 30           ; hit: show red for 30 frames
over:   COLOR 4
        LDI   r11, 215
        MOVE  r1, r11
        ADDI  r12, r1, 39
        LDI   r13, 230
        RECT  r12, r13
        MOVE  r2, r3
        ADDI  r12, r2, 23
        ADDI  r13, r3, 23
        RECT  r12, r13
        FRAME
        ADDI  r14, r14, -1
        BNE   r14, r0, over
        JMP   start

nohit:  LDI   r9, 240
        BLT   r3, r9, draw
        ADDI  r5, r5, 1         ; block passed: score up, faster
        LDI   r9, 9
        BEQ   r4, r9, newblk
        ADDI  r4, r4, 1
        JMP   newblk

draw:   COLOR 2                 ; green player
        LDI   r11, 215
        MOVE  r1, r11
        ADDI  r12, r1, 39
        LDI   r13, 230
        RECT  r12, r13
        COLOR 6                 ; yellow block
        MOVE  r2, r3
        ADDI  r12, r2, 23
        ADDI  r13, r3, 23
        RECT  r12, r13
        BEQ   r5, r0, show
        COLOR 3                 ; score bar, 8 pixels per point
        MOVE  r0, r0
        ADD   r12, r5, r5
        ADD   r12, r12, r12
        ADD   r12, r12, r12
        ADDI  r12, r12, -1
        LDI   r13, 3
        RECT  r12, r13
show:   FRAME
        JMP   loop
