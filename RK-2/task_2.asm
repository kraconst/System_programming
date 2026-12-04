format elf64
public _start

include '../Lab_7/func.asm'

CLONE_VM = 0x100 ; потомок работает в том же адресном пространстве, что и родитель
SIGCHLD = 17 ; сигнал родителю при завершении потомка, без него wait4 не увидит потомка
CLONE_FLAGS = CLONE_VM or SIGCHLD
STACK_SIZE = 4096
MAX_N = 1000

section '.data' writable
    error db "error: N must be from 1 to 1000", 0xa, 0
    msg_before db "Исходный массив: ", 0
    msg_after db "Результат: ", 0

section '.bss' writable
    stack_1 rb STACK_SIZE ; при CLONE_VM память общая, поэтому каждому потомку нужен свой стек
    stack_2 rb STACK_SIZE
    address rq 1
    n rq 1
    status rd 1
    numbuf rb 32

section '.text' executable
    _start:
        pop rcx
        cmp rcx, 2
        jl .err

        mov rsi, [rsp+8]
        call str_number
        cmp rax, 0
        je .err
        cmp rax, MAX_N
        ja .err
        mov [n], rax

        mov rbx, 8
        mul rbx ; размер массива N * 8 байт
        mov rsi, rax
        mov rdi, 0
        mov rdx, 0x3 ; PROT_READ | PROT_WRITE
        mov r10, 0x22 ; MAP_PRIVATE | MAP_ANONYMOUS
        mov r8, -1
        mov r9, 0
        mov rax, 9 ; sys_mmap
        syscall
        mov [address], rax

        mov rsi, rax
        xor rcx, rcx
    .fill:
        mov rax, [n] ; элемент с индексом i равен N - i
        sub rax, rcx
        mov [rsi + rcx*8], rax
        inc rcx
        cmp rcx, [n]
        jb .fill

        mov rsi, msg_before
        call print_str
        call print_array

        mov rdi, CLONE_FLAGS
        mov rsi, STACK_SIZE ; стек растёт вниз, поэтому передаём адрес конца области
        add rsi, stack_1
        mov rax, 56 ; sys_clone
        syscall
        cmp rax, 0 ; в потомке rax = 0, в родителе - pid потомка
        je child_double
        mov r12, rax

        mov rdi, CLONE_FLAGS
        mov rsi, STACK_SIZE
        add rsi, stack_2
        mov rax, 56
        syscall
        cmp rax, 0
        je child_zero
        mov r13, rax

        mov rdi, r12 ; ждём завершения первого потомка
        mov rsi, status
        xor rdx, rdx
        xor r10, r10
        mov rax, 61 ; sys_wait4
        syscall

        mov rdi, r13 ; и второго
        mov rsi, status
        xor rdx, rdx
        xor r10, r10
        mov rax, 61
        syscall

        mov rsi, msg_after
        call print_str
        call print_array

        mov rdi, [address]
        mov rax, [n]
        mov rbx, 8
        mul rbx
        mov rsi, rax
        mov rax, 11 ; sys_munmap
        syscall
        call exit

    .err:
        mov rsi, error
        call print_str
        call exit

child_double:
    mov rsi, [address] ; память общая (CLONE_VM), потомок меняет массив родителя
    xor rcx, rcx
    .loop:
        cmp rcx, [n]
        jae .done
        mov rax, [rsi + rcx*8]
        add [rsi + rcx*8], rax ; x + x = 2x
        add rcx, 2
        jmp .loop
    .done:
        call exit

child_zero:
    mov rsi, [address]
    mov rcx, 1
    mov rbx, 3
    .loop:
        cmp rcx, [n]
        jae .done
        mov rax, [rsi + rcx*8]
        xor rdx, rdx
        div rbx
        cmp rdx, 0 ; остаток от деления на 3
        jne .next
        mov qword [rsi + rcx*8], 0
    .next:
        add rcx, 2
        jmp .loop
    .done:
        call exit

; Функция вывода массива в одну строку через пробел
print_array:
    mov rsi, [address]
    xor rcx, rcx
    .loop:
        mov rax, [rsi + rcx*8]
        mov rdi, numbuf
        call append_num
        mov byte [rdi], ' '
        mov byte [rdi+1], 0
        push rsi
        mov rsi, numbuf
        call print_str
        pop rsi
        inc rcx
        cmp rcx, [n]
        jb .loop
    call new_line
    ret
