.section .text.init
    .globl _start
    .option norelax

_start:
    la      sp, __stack_top
    la      gp, __global_pointer$

    /* Zero .bss */
    la      t0, __bss_start
    la      t1, __bss_end
1:
    bgeu    t0, t1, 2f
    sw      zero, 0(t0)
    addi    t0, t0, 4
    j       1b
2:
    call    main

    /* Write TOHOST (0x30000010): 0xCAFE0001 on PASS (a0==0), else 0xDEADxxxx */
    lui     t0, 0x30000
    bne     a0, zero, 3f
    li      t1, 0xCAFE0001
    sw      t1, 0x10(t0)
    j       _halt
3:
    li      t1, 0xDEAD0000
    andi    a0, a0, 0xFF
    or      t1, t1, a0
    sw      t1, 0x10(t0)

_halt:
    j       _halt