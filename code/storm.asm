; Cube Storm: a benchmark. Hold button 0 to add 3D cubes, button 1 to remove.
; Every cube has its own angle, and is rotated and drawn again in every frame.
; Every cube runs the same number of instructions, so the game window can work
; out how many cubes there are from the GPU's instruction counter.
;
; r1 angle     r2 number of cubes   r3 cube counter   r15 angle of this cube
; r5, r6 centre of this cube        r7-r10 its corner positions

        LDI   r1, 0
        LDI   r2, 1

frame:  ADDI  r1, r1, 1
        BTN   r14, 1
        BEQ   r14, r0, noadd
        LDI   r14, 2000
        BLT   r14, r2, noadd
        ADDI  r2, r2, 2
noadd:  BTN   r14, 2
        BEQ   r14, r0, nosub
        LDI   r14, 3
        BLT   r2, r14, nosub
        ADDI  r2, r2, -2
nosub:  LDI   r3, 0
        LDI   r5, 160
        LDI   r6, 120
        ADD   r15, r1, r0

; ---- rotate ----
cube:   SIN   r12, r15
        ADDI  r11, r15, 16
        SIN   r11, r11          ; cosine
        LDI   r14, 24           ; half the cube size
        ADD   r7, r11, r12
        MUL   r7, r7, r14       ; A = 24 (cos + sin)
        SUB   r8, r11, r12
        MUL   r8, r8, r14       ; B = 24 (cos - sin)
        LDI   r14, 142          ; sin(tilt) x 256
        MUL   r9, r8, r14
        MUL   r10, r7, r14

; ---- top square, then bottom square ----
        COLOR 3
        ADDI  r13, r6, -20
square: ADD   r11, r5, r7
        ADD   r12, r13, r9
        MOVE  r11, r12
        ADD   r11, r5, r8
        SUB   r12, r13, r10
        LINE  r11, r12
        SUB   r11, r5, r7
        SUB   r12, r13, r9
        LINE  r11, r12
        SUB   r11, r5, r8
        ADD   r12, r13, r10
        LINE  r11, r12
        ADD   r11, r5, r7
        ADD   r12, r13, r9
        LINE  r11, r12
        ADDI  r4, r6, 20
        BEQ   r13, r4, posts
        ADD   r13, r4, r0
        JMP   square

; ---- four upright edges ----
posts:  COLOR 6
        ADD   r11, r5, r7
        ADD   r12, r13, r9
        MOVE  r11, r12
        ADDI  r12, r12, -40
        LINE  r11, r12
        ADD   r11, r5, r8
        SUB   r12, r13, r10
        MOVE  r11, r12
        ADDI  r12, r12, -40
        LINE  r11, r12
        SUB   r11, r5, r7
        SUB   r12, r13, r9
        MOVE  r11, r12
        ADDI  r12, r12, -40
        LINE  r11, r12
        SUB   r11, r5, r8
        ADD   r12, r13, r10
        MOVE  r11, r12
        ADDI  r12, r12, -40
        LINE  r11, r12

; ---- place for the next cube (both ways take the same number of steps) ----
        ADDI  r15, r15, 5
        ADDI  r5, r5, 97
        LDI   r14, 281
        BLT   r5, r14, keepx
        ADDI  r5, r5, -241
        JMP   doney
keepx:  ADD   r0, r0, r0
        ADD   r0, r0, r0
doney:  ADDI  r6, r6, 61
        LDI   r14, 201
        BLT   r6, r14, keepy
        ADDI  r6, r6, -161
        JMP   next
keepy:  ADD   r0, r0, r0
        ADD   r0, r0, r0
next:   ADDI  r3, r3, 1
        BLT   r3, r2, cube

        FRAME
        JMP   frame
