; 3D road racer. Button 0 = right, button 1 = left
;
; The 3D idea: the horizon is at y = 80. A thing at distance value d is drawn
; at y = 80 + d, and its size and sideways position are multiplied by d.
; Small d = far away and tiny. Large d = close and big.
;
; r1 my car x     r2 lane of other car (-144, 0, 144)   r3 its d
; r4 speed        r5 score    r6 random    r7 road marks    r15 crash timer

        LDI   r6, 1
start:  LDI   r1, 160
        LDI   r4, 4
        LDI   r5, 0
        LDI   r7, 80
        LDI   r15, 0

; ---- new car in a random lane: random = random x 3 mod 31 ----
newcar: ADD   r8, r6, r6
        ADD   r6, r8, r6
        LDI   r8, 31
mod:    BLT   r6, r8, pick
        SUB   r6, r6, r8
        JMP   mod
pick:   LDI   r3, 4             ; far away
        LDI   r2, -144          ; left lane
        LDI   r8, 11
        BLT   r6, r8, frame
        LDI   r2, 0             ; middle lane
        LDI   r8, 21
        BLT   r6, r8, frame
        LDI   r2, 144           ; right lane

; ---- steering ----
frame:  BNE   r15, r0, road     ; crashed: everything stands still
        BTN   r8, 1
        BEQ   r8, r0, noright
        LDI   r8, 280
        BEQ   r1, r8, noright
        ADDI  r1, r1, 4
noright: BTN  r8, 2
        BEQ   r8, r0, noleft
        LDI   r8, 40
        BEQ   r1, r8, noleft
        ADDI  r1, r1, -4

; ---- move the other car and the road marks: closer things move faster ----
noleft: MUL   r8, r3, r4
        ADD   r3, r3, r8
        ADDI  r3, r3, 1
        MUL   r8, r7, r4
        ADD   r7, r7, r8
        ADDI  r7, r7, 1
        LDI   r8, 160
        BLT   r7, r8, passed
        LDI   r8, 128           ; marks repeat at every doubling, so halve
        MUL   r7, r7, r8

passed: LDI   r8, 175
        BLT   r3, r8, crash
        ADDI  r5, r5, 1         ; car passed: score up, faster
        LDI   r8, 16
        BEQ   r4, r8, newcar
        ADDI  r4, r4, 1
        JMP   newcar

; ---- crash if the car is beside me and less than 48 pixels away ----
crash:  LDI   r8, 135
        BLT   r3, r8, road
        LDI   r8, 160
        BLT   r8, r3, road
        MUL   r8, r3, r2
        ADDI  r8, r8, 160
        SUB   r8, r8, r1
        LDI   r9, 47
        BLT   r9, r8, road
        LDI   r9, -47
        BLT   r8, r9, road
        LDI   r15, 45           ; show the crash for 45 frames

; ---- horizon and road edges ----
road:   COLOR 3
        LDI   r9, 80
        MOVE  r0, r9
        LDI   r8, 319
        LINE  r8, r9
        COLOR 5
        LDI   r8, 160
        LDI   r10, 239
        LDI   r11, 16
        MOVE  r8, r9
        LINE  r11, r10
        LDI   r11, 304
        MOVE  r8, r9
        LINE  r11, r10

; ---- centre marks and roadside posts, each twice as close as the last ----
        ADD   r14, r7, r0       ; d x 16
marks:  LDI   r8, 16
        MUL   r9, r14, r8
        ADDI  r9, r9, 80        ; ground y
        LDI   r8, 21
        MUL   r10, r14, r8
        ADDI  r10, r10, 80      ; near end of the mark
        LDI   r8, 1
        MUL   r11, r14, r8      ; half width
        ADDI  r12, r11, 160
        LDI   r8, 160
        SUB   r11, r8, r11
        COLOR 7
        MOVE  r11, r9
        RECT  r12, r10
        LDI   r8, 18
        MUL   r11, r14, r8      ; how far the posts are from the centre
        LDI   r8, 4
        MUL   r10, r14, r8
        SUB   r10, r9, r10      ; top of the posts
        COLOR 3
        ADDI  r12, r11, 160
        MOVE  r12, r9
        LINE  r12, r10
        LDI   r8, 160
        SUB   r12, r8, r11
        MOVE  r12, r9
        LINE  r12, r10
        ADD   r14, r14, r14
        LDI   r8, 2600
        BLT   r14, r8, marks

; ---- other car: every size is a multiple of d ----
        MUL   r9, r3, r2
        ADDI  r9, r9, 160       ; centre x
        ADDI  r10, r3, 80       ; bottom y
        LDI   r8, 24
        MUL   r11, r3, r8
        SUB   r11, r10, r11     ; top of the body
        LDI   r8, 44
        MUL   r12, r3, r8       ; half width
        COLOR 6
        SUB   r13, r9, r12
        MOVE  r13, r10
        ADD   r13, r9, r12
        RECT  r13, r11
        LDI   r8, 28
        MUL   r12, r3, r8
        LDI   r8, 20
        MUL   r8, r3, r8
        SUB   r8, r11, r8       ; top of the roof
        SUB   r13, r9, r12
        MOVE  r13, r11
        ADD   r13, r9, r12
        RECT  r13, r8

; ---- my car: green, or red after a crash ----
        COLOR 2
        BEQ   r15, r0, mycar
        COLOR 4
mycar:  ADDI  r8, r1, -22
        LDI   r9, 230
        MOVE  r8, r9
        ADDI  r8, r1, 22
        LDI   r9, 216
        RECT  r8, r9
        ADDI  r8, r1, -13
        MOVE  r8, r9
        ADDI  r8, r1, 13
        LDI   r9, 205
        RECT  r8, r9

; ---- score bar, 8 pixels per car passed ----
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
