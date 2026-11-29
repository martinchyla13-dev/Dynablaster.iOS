# SPDX-License-Identifier: GPL-2.0-or-later
# Self-contained DOS fixture. Horizontal bands reflect keyboard IRQ state:
# blue background, green right arrow held, red overlap, yellow Space count.
.code16
.intel_syntax noprefix
.global _start
_start:
    push cs
    pop ds
    mov ax, 0x13
    int 0x10
    xor ax, ax
    mov es, ax
    cli
    mov ax, word ptr es:[0x24]
    mov word ptr [old_offset], ax
    mov ax, word ptr es:[0x26]
    mov word ptr [old_segment], ax
    mov word ptr es:[0x24], offset keyboard
    mov word ptr es:[0x26], cs
    sti
    # Program PIT channel 2 for roughly 440 Hz and enable the PC speaker.
    mov al, 0xb6
    out 0x43, al
    mov ax, 2712
    out 0x42, al
    mov al, ah
    out 0x42, al
    in al, 0x61
    or al, 3
    out 0x61, al
    mov ax, 0xa000
    mov es, ax
    xor di, di
    mov ax, 0x0909
    mov cx, 32000
    rep stosw
    # A 6 × 8 synthetic bomb silhouette inside the tile at x=64, y=180.
    mov di, 58949
    mov ax, 0x0c0c
    mov dx, 8
draw_test_bomb:
    mov cx, 3
    rep stosw
    add di, 314
    dec dx
    jne draw_test_bomb
render:
    hlt
    cmp byte ptr [quit], 0
    jne finish
    mov di, 6400
    mov cx, 3200
    mov al, byte ptr [right_color]
    mov ah, al
    rep stosw
    mov di, 19200
    mov cx, 3200
    mov al, byte ptr [overlap]
    mov ah, al
    rep stosw
    mov di, 32000
    mov cx, 3200
    mov al, byte ptr [count_color]
    mov ah, al
    rep stosw
    mov di, 38400
    mov cx, 3200
    mov al, byte ptr [alt_color]
    mov ah, al
    rep stosw
    mov di, 51200
    mov cx, 3200
    mov al, byte ptr [alt_count]
    mov ah, al
    rep stosw
    jmp render
finish:
    xor ax, ax
    mov es, ax
    cli
    mov ax, word ptr [old_offset]
    mov word ptr es:[0x24], ax
    mov ax, word ptr [old_segment]
    mov word ptr es:[0x26], ax
    sti
    in al, 0x61
    and al, 0xfc
    out 0x61, al
    mov ax, 3
    int 0x10
    mov dx, offset result_name
    xor cx, cx
    mov ah, 0x3c
    int 0x21
    jc exit_dos
    mov bx, ax
    mov dx, offset result
    mov cx, 3
    mov ah, 0x40
    int 0x21
    mov ah, 0x3e
    int 0x21
exit_dos:
    mov ax, 0x4c00
    int 0x21
keyboard:
    push ax
    in al, 0x60
    cmp al, 1
    jne right
    mov byte ptr cs:[quit], 1
    jmp acknowledge
right:
    cmp al, 0x4d
    jne right_up
    mov byte ptr cs:[right_color], 10
    jmp acknowledge
right_up:
    cmp al, 0xcd
    jne space
    mov byte ptr cs:[right_color], 9
    jmp acknowledge
space:
    cmp al, 0x39
    jne alt
    inc byte ptr cs:[space_seen]
    add byte ptr cs:[count_color], 1
    cmp byte ptr cs:[right_color], 10
    jne acknowledge
    inc byte ptr cs:[space_moving]
    mov byte ptr cs:[overlap], 12
    jmp acknowledge
alt:
    cmp al, 0xb8
    je alt_release
    cmp al, 0x9d
    jne alt_make
alt_release:
    mov byte ptr cs:[alt_color], 9
    jmp acknowledge
alt_make:
    cmp al, 0x38
    je detonation
    cmp al, 0x1d
    jne acknowledge
detonation:
    mov byte ptr cs:[alt_color], 11
    cmp byte ptr cs:[right_color], 10
    jne acknowledge
    inc byte ptr cs:[alt_moving]
    inc byte ptr cs:[alt_count]
    and byte ptr cs:[alt_count], 3
    or byte ptr cs:[alt_count], 12
acknowledge:
    in al, 0x61
    mov ah, al
    or al, 0x80
    out 0x61, al
    mov al, ah
    out 0x61, al
    mov al, 0x20
    out 0x20, al
    pop ax
    iret
right_color: .byte 9
overlap: .byte 9
count_color: .byte 13
alt_color: .byte 9
alt_count: .byte 12
quit: .byte 0
old_offset: .word 0
old_segment: .word 0
result_name: .asciz "PROBE.DAT"
result:
space_seen: .byte 0
space_moving: .byte 0
alt_moving: .byte 0
