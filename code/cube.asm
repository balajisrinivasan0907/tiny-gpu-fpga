; Rotating 3D wireframe cube
        LDI   r1, 0             ; angle, 64 steps = full turn
        LDI   r2, 60            ; half the cube size
        LDI   r3, 142           ; sin(tilt) x 256

frame:  SIN   r4, r1            ; sine
        ADDI  r5, r1, 16
        SIN   r5, r5            ; cosine
        ADD   r6, r5, r4
        MUL   r6, r6, r2        ; A = 60 (cos + sin)
        SUB   r7, r5, r4
        MUL   r7, r7, r2        ; B = 60 (cos - sin)
        MUL   r8, r7, r3        ; tilt: how far down each corner moves
        MUL   r9, r6, r3
        LDI   r10, 160          ; screen centre
        ADD   r11, r10, r6      ; x of the four corners
        ADD   r13, r10, r7
        SUB   r12, r10, r6
        SUB   r14, r10, r7

        LDI   r15, 70           ; top square first
square: COLOR 4                 ; red
        ADD   r5, r15, r8
        MOVE  r11, r5
        SUB   r5, r15, r9
        LINE  r13, r5
        SUB   r5, r15, r8
        LINE  r12, r5
        ADD   r5, r15, r9
        LINE  r14, r5
        ADD   r5, r15, r8
        LINE  r11, r5
        LDI   r4, 170
        BEQ   r15, r4, posts
        LDI   r15, 170          ; then the bottom square
        JMP   square

posts:  COLOR 2                 ; green vertical edges
        LDI   r4, 100
        ADD   r5, r15, r8
        MOVE  r11, r5
        SUB   r5, r5, r4
        LINE  r11, r5
        SUB   r5, r15, r9
        MOVE  r13, r5
        SUB   r5, r5, r4
        LINE  r13, r5
        SUB   r5, r15, r8
        MOVE  r12, r5
        SUB   r5, r5, r4
        LINE  r12, r5
        ADD   r5, r15, r9
        MOVE  r14, r5
        SUB   r5, r5, r4
        LINE  r14, r5

        FRAME
        ADDI  r1, r1, 1
        JMP   frame
