format ELF64

    public _start

    extrn initscr
    extrn start_color
    extrn init_pair
    extrn getmaxx
    extrn getmaxy
    extrn noecho
    extrn cbreak
    extrn stdscr
    extrn move
    extrn addch
    extrn clear
    extrn refresh
    extrn timeout
    extrn getch
    extrn usleep
    extrn endwin
    extrn exit

    A = 8 ; амплитуда волны в строках
    T = 4*A ; период в столбцах: при T = 4A наклон 4A/T = 1, волна без ступенек
    DELAY = 50000 ; задержка между шагами в микросекундах

    section '.bss' writable

    xmax dq 1
    ymax dq 1
    top dq 1 ; верхняя строка волны
    x dq 1
    phase dq 1 ; положение внутри периода: 0..T-1
    palette dq 1

    section '.text' executable
        _start:

            call initscr
            call noecho
            call cbreak

            mov rdi, [stdscr]
            call getmaxx
            mov [xmax], rax
            mov rdi, [stdscr]
            call getmaxy
            mov [ymax], rax

            call start_color
            mov rdi, 1
            mov rsi, 6 ; голубой цвет символа
            mov rdx, 6 ; голубой цвет фона
            call init_pair
            mov qword [palette], 0x120 ; пробел (0x20) | COLOR_PAIR(1)

            mov rax, [ymax]
            xor rdx, rdx
            mov rbx, 2
            div rbx
            sub rax, A ; волна займёт строки от середина-A до середина+A
            mov [top], rax

            mov qword [x], 0
            mov qword [phase], 0
            mov rdi, 0
            call timeout ; getch не ждёт нажатия клавиши

        .main_loop:
            mov rax, [phase]
            cmp rax, T/2 ; первая половина периода - спуск
            jb .calc
            mov rbx, T ; вторая половина - подъём: отражаем фазу p -> T - p
            sub rbx, rax
            mov rax, rbx

        .calc:
            mov rbx, 4*A
            mul rbx
            xor rdx, rdx
            mov rbx, T
            div rbx ; d = 4A*p/T - смещение от верхней границы
            add rax, [top]

            mov rdi, rax ; move(y, x) - сначала строка
            mov rsi, [x]
            call move
            mov rdi, [palette]
            call addch
            call refresh

            mov rdi, DELAY
            call usleep

            call getch
            cmp eax, 'q'
            je .quit

            inc qword [phase]
            cmp qword [phase], T
            jb .next_x
            mov qword [phase], 0 ; новый период (замена p mod T)

        .next_x:
            inc qword [x]
            mov rax, [x]
            cmp rax, [xmax]
            jb .main_loop
            mov qword [x], 0
            call clear ; у правого края очищаем экран, фаза сохраняется - волна без разрыва
            jmp .main_loop

        .quit:
            call endwin
            xor rdi, rdi
            call exit
