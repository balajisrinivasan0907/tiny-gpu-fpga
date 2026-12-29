; 3D space shooter. Button 0 = right, button 1 = left. The ship fires by itself.
;
; Everything flies out from the point (160, 100). A thing at distance value d
; is drawn at x = 160 + slope x d / 256, y = 100 + 196 x d / 256.
;
; r1 ship x     r2 enemy slope    r3 enemy d     r4 speed   r5 score
; r6 random     r7 star phase     r13 bullet d   r14 bullet slope
; r15 crash timer                 r8-r12 are for working things out

        LDI   r6, 1
start:  LDI   r1, 160
        LDI   r4, 3
        LDI   r5, 0
        LDI   r7, 0
        LDI   r13, 0
        LDI   r14, 0
        LDI   r15, 0

; ---- new enemy: random = random x 3 mod 31, slope = random x 13 - 208 ----
newfoe: ADD   r8, r6, r6
        ADD   r6, r8, r6
        LDI   r8, 31
mod:    BLT   r6, r8, pick
        SUB   r6, r6, r8
        JMP   mod
pick:   LDI   r8, 3328
        MUL   r2, r6, r8
        ADDI  r2, r2, -208
        LDI   r3, 4

; ---- steering ----
frame:  BNE   r15, r0, draw     ; crashed: everything stands still
        BTN   r8, 1
        BEQ   r8, r0, noright
        LDI   r8, 280
        BEQ   r1, r8, noright
        ADDI  r1, r1, 5
noright: BTN  r8, 2
        BEQ   r8, r0, noleft
        LDI   r8, 40
        BEQ   r1, r8, noleft
        ADDI  r1, r1, -5

; ---- stars and bullet ----
noleft: ADDI  r7, r7, 5
        LDI   r8, 200
        BLT   r7, r8, fire
        SUB   r7, r7, r8
fire:   LDI   r8, 6
        BLT   r8, r13, fly      ; bullet still on its way
        ADDI  r8, r1, -160      ; new bullet, aimed from the ship
        LDI   r9, 437
        MUL   r14, r8, r9
        LDI   r13, 150
fly:    LDI   r8, 20
        MUL   r8, r13, r8
        SUB   r13, r13, r8
        ADDI  r13, r13, -1

; ---- enemy comes closer; does the bullet hit it? ----
        MUL   r8, r3, r4
        ADD   r3, r3, r8
        ADDI  r3, r3, 1
        BLT   r3, r13, nohit    ; bullet has not reached it yet
        SUB   r8, r14, r2
        LDI   r9, 45
        BLT   r9, r8, nohit
        LDI   r9, -45
        BLT   r8, r9, nohit
        LDI   r13, 0            ; hit: score up, next enemy faster
        ADDI  r5, r5, 1
        LDI   r8, 14
        BEQ   r4, r8, newfoe
        ADDI  r4, r4, 1
        JMP   newfoe

nohit:  LDI   r8, 150           ; has the enemy reached the ship?
        BLT   r3, r8, draw
        MUL   r8, r3, r2
        ADDI  r8, r8, 160
        SUB   r8, r8, r1
        LDI   r9, 40
        BLT   r9, r8, newfoe
        LDI   r9, -40
        BLT   r8, r9, newfoe
        LDI   r15, 45           ; crash: show it for 45 frames

; ---- 32 stars, each a short line pointing away from the centre ----
draw:   COLOR 7
        LDI   r8, 0             ; direction
        ADD   r12, r7, r0       ; distance from the centre
star:   SIN   r9, r8
        MUL   r9, r9, r12
        ADDI  r9, r9, 100
        ADDI  r10, r8, 16
        SIN   r10, r10
        MUL   r10, r10, r12
        ADDI  r10, r10, 160
        MOVE  r10, r9
        ADDI  r11, r12, 6
        SIN   r9, r8
        MUL   r9, r9, r11
        ADDI  r9, r9, 100
        ADDI  r10, r8, 16
        SIN   r10, r10
        MUL   r10, r10, r11
        ADDI  r10, r10, 160
        LINE  r10, r9
        ADDI  r12, r12, 61
        LDI   r11, 200
        BLT   r12, r11, nextst
        SUB   r12, r12, r11
nextst: ADDI  r8, r8, 11
        LDI   r11, 352
        BLT   r8, r11, star

; ---- enemy: a diamond with a cockpit, every size is a multiple of d ----
        COLOR 4
        MUL   r8, r3, r2
        ADDI  r8, r8, 160       ; centre x
        LDI   r9, 196
        MUL   r9, r3, r9
        ADDI  r9, r9, 100       ; centre y
        LDI   r10, 44
        MUL   r10, r3, r10      ; half width
        LDI   r11, 22
        MUL   r11, r3, r11      ; half height
        SUB   r12, r8, r10
        MOVE  r12, r9
        SUB   r12, r9, r11
        LINE  r8, r12
        ADD   r12, r8, r10
        LINE  r12, r9
        ADD   r12, r9, r11
        LINE  r8, r12
        SUB   r12, r8, r10
        LINE  r12, r9
        ADD   r12, r8, r10
        LINE  r12, r9
        COLOR 6
        LDI   r10, 8
        MUL   r10, r3, r10
        SUB   r11, r8, r10
        SUB   r12, r9, r10
        MOVE  r11, r12
        ADD   r11, r8, r10
        ADD   r12, r9, r10
        RECT  r11, r12

; ---- bullet ----
        BEQ   r13, r0, ship
        COLOR 3
        MUL   r8, r13, r14
        ADDI  r8, r8, 160
        LDI   r9, 196
        MUL   r9, r13, r9
        ADDI  r9, r9, 100
        MOVE  r8, r9
        LDI   r10, 16
        MUL   r10, r13, r10
        ADD   r9, r9, r10
        ADDI  r8, r8, 2
        RECT  r8, r9

; ---- ship: green, or red after a crash ----
ship:   COLOR 2
        BEQ   r15, r0, myship
        COLOR 4
myship: LDI   r9, 198
        MOVE  r1, r9
        ADDI  r8, r1, -24
        LDI   r10, 222
        LINE  r8, r10
        LDI   r11, 214
        LINE  r1, r11
        ADDI  r8, r1, 24
        LINE  r8, r10
        LINE  r1, r9
        ADDI  r8, r1, -4
        LDI   r9, 204
        MOVE  r8, r9
        ADDI  r8, r1, 4
        LDI   r9, 220
        RECT  r8, r9

; ---- score bar, 8 pixels per enemy ----
        BEQ   r5, r0, show
        COLOR 7
        MOVE  r0, r0
        ADD   r8, r5, r5
        ADD   r8, r8, r8
        ADD   r8, r8, r8
        ADDI  r8, r8, -1
        LDI   r9, 3
        RECT  r8, r9

show:   FRAME
        BEQ   r15, r0, frame
        ADDI  r15, r15, -1
        BNE   r15, r0, frame
        JMP   start
