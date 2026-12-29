# Starts Windows Setup on a computer with a legacy BIOS. Written for Sufur, GPL-3.0-or-later.
#
#   mbr     sector 0 of the drive: loads the first sector of the active partition
#   vbr     sector 0 of the FAT32 partition: loads `stage2`
#   stage2  reserved sectors 12-15 of the partition: loads BOOTMGR from the root folder to
#           2000:0000 and jumps there, with the BIOS drive number in DL and the BPB at 0:7C00
#
# The partition table and the BPB are not part of this code; Sufur keeps the ones on the drive.
# Every address is written as `label - section start + load address`, so nothing needs linking.

.code16

# ---------------------------------------------------------------- mbr, runs at 0:0600
.set MBR, 0x600
mbr:
    cli
    xorw %ax, %ax
    movw %ax, %ss
    movw $0x7c00, %sp
    movw %ax, %ds
    movw %ax, %es
    sti
    cld
    movw $0x7c00, %si
    movw $MBR, %di
    movw $256, %cx
    rep movsw
    ljmp $0, $(mbr_moved - mbr + MBR)
mbr_moved:
    movw $(MBR + 0x1be), %si
    movw $4, %cx
1:  testb $0x80, (%si)
    jnz 2f
    addw $16, %si
    loop 1b
    jmp mbr_fail
2:  movl 8(%si), %eax
    movl %eax, (mbr_dap - mbr + MBR + 8)
    movw $3, %di
3:  pushw %si
    pushw %dx
    movw $(mbr_dap - mbr + MBR), %si
    movb $0x42, %ah
    int $0x13
    popw %dx
    popw %si
    jnc 4f
    xorw %ax, %ax
    pushw %dx
    int $0x13
    popw %dx
    decw %di
    jnz 3b
    jmp mbr_fail
4:  cmpw $0xaa55, (0x7dfe)
    jne mbr_fail
    ljmp $0, $0x7c00
mbr_fail:
    movw $(mbr_text - mbr + MBR), %si
5:  lodsb
    testb %al, %al
    jz 6f
    movb $0x0e, %ah
    movw $7, %bx
    int $0x10
    jmp 5b
6:  hlt
    jmp 6b
.balign 4
mbr_dap:
    .byte 16, 0
    .word 1, 0x7c00, 0
    .long 0, 0
mbr_text:
    .asciz "Sufur: cannot read the USB drive"
.org mbr + 440

# ---------------------------------------------------------------- vbr, runs at 0:7C00
.set VBR, 0x7c00
.set DRIVE, 0x7c40          # BPB: BIOS drive number
.set HIDDEN, 0x7c1c         # BPB: first sector of the partition
vbr:
    cli
    xorw %ax, %ax
    movw %ax, %ss
    movw $0x7bf0, %sp
    movw %ax, %ds
    movw %ax, %es
    sti
    cld
    movb %dl, DRIVE
    movl HIDDEN, %eax
    addl $12, %eax
    movl %eax, (vbr_dap - vbr + VBR + 0x5a + 8)
    movw $3, %di
1:  movw $(vbr_dap - vbr + VBR + 0x5a), %si
    movb $0x42, %ah
    movb DRIVE, %dl
    int $0x13
    jnc 2f
    xorw %ax, %ax
    movb DRIVE, %dl
    int $0x13
    decw %di
    jnz 1b
    jmp 3f
2:  cmpl $0x46465553, (0x7e00)      # "SUFF"
    jne 3f
    ljmp $0, $0x7e04
3:  movw $(vbr_text - vbr + VBR + 0x5a), %si
4:  lodsb
    testb %al, %al
    jz 5f
    movb $0x0e, %ah
    movw $7, %bx
    int $0x10
    jmp 4b
5:  hlt
    jmp 5b
.balign 4
vbr_dap:
    .byte 16, 0
    .word 4, 0x7e00, 0
    .long 0, 0
vbr_text:
    .asciz "Sufur: cannot read the USB drive"
.org vbr + 420              # 0x5a...0x1fd

# ---------------------------------------------------------------- stage2, runs at 0:7E00
.set S2, 0x7e00
.set FATBUF, 0x9000
.set DIRBUF, 0x9200
.set LOADSEG, 0x2000
stage2:
    .ascii "SUFF"
    # fatStart = hidden + reserved; dataStart = fatStart + fats * sectorsPerFAT
    movzwl 0x7c0e, %eax
    addl HIDDEN, %eax
    movl %eax, (fat_start - stage2 + S2)
    movzbl 0x7c10, %ecx
    movl 0x7c24, %eax
    mull %ecx
    addl (fat_start - stage2 + S2), %eax
    movl %eax, (data_start - stage2 + S2)

    # Look for BOOTMGR in the root folder.
    movl 0x7c2c, %eax
dir_cluster:
    movl %eax, (cluster - stage2 + S2)
    call cluster_lba
    movzbw 0x7c0d, %cx
dir_sector:
    pushw %cx
    pushl %eax
    movw $1, %cx
    movw $DIRBUF, %bx
    xorw %dx, %dx
    call read
    movw $DIRBUF, %si
    movw $16, %cx
dir_entry:
    cmpb $0, (%si)
    je not_found
    testb $0x18, 11(%si)            # skip labels, long names and folders
    jnz 1f
    pushw %si
    pushw %cx
    movw $(file_name - stage2 + S2), %di
    movw $11, %cx
    repe cmpsb
    popw %cx
    popw %si
    je found
1:  addw $32, %si
    loop dir_entry
    popl %eax
    popw %cx
    incl %eax
    loop dir_sector
    call next_cluster
    jc not_found
    jmp dir_cluster

found:
    movw 20(%si), %ax
    shll $16, %eax
    movw 26(%si), %ax
    movl %eax, (cluster - stage2 + S2)
    movl 28(%si), %eax
    addl $511, %eax
    shrl $9, %eax
    jz not_found
    movl %eax, (left - stage2 + S2)
    # It has to fit between 128 KB and the end of conventional memory.
    int $0x12
    movzwl %ax, %eax
    subl $128, %eax
    shll $1, %eax
    cmpl (left - stage2 + S2), %eax
    jb too_large
    movw $LOADSEG, (segment - stage2 + S2)

load_cluster:
    call cluster_lba
    movzbw 0x7c0d, %cx
load_part:                          # at most 64 sectors at a time, never across 64 KB
    pushw %cx
    cmpw $64, %cx
    jbe 1f
    movw $64, %cx
1:  movzwl %cx, %ebx
    cmpl (left - stage2 + S2), %ebx
    jbe 2f
    movw (left - stage2 + S2), %cx
2:  movw (segment - stage2 + S2), %dx
    xorw %bx, %bx
    call read
    movzwl %cx, %ebx
    addl %ebx, %eax
    subl %ebx, (left - stage2 + S2)
    jz start
    shlw $5, %bx
    addw %bx, (segment - stage2 + S2)
    movw %cx, %bx
    popw %cx
    subw %bx, %cx
    jnz load_part
    call next_cluster
    jc disk_error                   # the chain ends before the file does
    jmp load_cluster

start:
    movw $0x7bf0, %sp
    movb DRIVE, %dl
    ljmp $LOADSEG, $0

# cluster -> eax = its first sector
cluster_lba:
    movl (cluster - stage2 + S2), %eax
    subl $2, %eax
    movzbl 0x7c0d, %ecx
    mull %ecx
    addl (data_start - stage2 + S2), %eax
    ret

# cluster -> cluster and eax = the next one; carry set at the end of the chain
next_cluster:
    movl (cluster - stage2 + S2), %eax
    shrl $7, %eax
    addl (fat_start - stage2 + S2), %eax
    cmpl (fat_cached - stage2 + S2), %eax
    je 1f
    movl %eax, (fat_cached - stage2 + S2)
    movw $1, %cx
    movw $FATBUF, %bx
    xorw %dx, %dx
    call read
1:  movw (cluster - stage2 + S2), %bx
    andw $127, %bx
    shlw $2, %bx
    movl FATBUF(%bx), %eax
    andl $0x0fffffff, %eax
    movl %eax, (cluster - stage2 + S2)
    cmpl $2, %eax
    jb disk_error
    cmpl $0x0ffffff7, %eax
    cmc
    ret

# Reads cx sectors from sector eax to dx:bx. Keeps all registers.
read:
    pushal
    movl %eax, (dap - stage2 + S2 + 8)
    movw %cx, (dap - stage2 + S2 + 2)
    movw %bx, (dap - stage2 + S2 + 4)
    movw %dx, (dap - stage2 + S2 + 6)
    movw $5, %di
1:  movw $(dap - stage2 + S2), %si
    movb $0x42, %ah
    movb DRIVE, %dl
    int $0x13
    jnc 2f
    xorw %ax, %ax
    movb DRIVE, %dl
    int $0x13
    decw %di
    jnz 1b
    jmp disk_error
2:  popal
    ret

not_found:
    movw $(text_missing - stage2 + S2), %si
    jmp print
too_large:
    movw $(text_large - stage2 + S2), %si
    jmp print
disk_error:
    movw $(text_disk - stage2 + S2), %si
print:
    lodsb
    testb %al, %al
    jz 1f
    movb $0x0e, %ah
    movw $7, %bx
    int $0x10
    jmp print
1:  hlt
    jmp 1b

file_name:    .ascii "BOOTMGR    "
text_missing: .asciz "Sufur: BOOTMGR is missing from the USB drive"
text_large:   .asciz "Sufur: BOOTMGR does not fit in memory"
text_disk:    .asciz "Sufur: cannot read the USB drive"
.balign 4
fat_start:    .long 0
data_start:   .long 0
fat_cached:   .long 0xffffffff
cluster:      .long 0
left:         .long 0
segment:      .word 0
.balign 4
dap:
    .byte 16, 0
    .word 0, 0, 0
    .long 0, 0
.org stage2 + 2048
