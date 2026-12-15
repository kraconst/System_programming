format elf64
public _start

include '../Lab_7/func.asm' ; библиотека функций из 7-й лабы
include 'net.asm' ; протокол и функции обмена сообщениями

section '.data' writable
    msg_error db "Ошибка: не удалось запустить сервер на порту 55555", 0xa, 0 ; socket, bind или listen вернул ошибку
    msg_start db "Сервер запущен на порту 55555, ожидание игроков...", 0xa, 0 ; сокет готов принимать подключения
    msg_x_joined db "Игрок X подключился", 0xa, 0 ; первый клиент пары
    msg_o_joined db "Игрок O подключился, партия началась", 0xa, 0 ; второй клиент пары
    msg_game_over db "Партия завершена", 0xa, 0 ; печатает дочерний процесс перед выходом

    msg_you_x db "Соперник найден! Вы играете за X.", 0xa, 0 ; знак первого игрока
    msg_you_o db "Соперник найден! Вы играете за O.", 0xa, 0 ; знак второго игрока
    msg_turn db "Ваш ход, введите номер свободной клетки (1-9): ", 0 ; без '\n' - ввод в той же строке
    msg_wait db "Ход соперника, ожидайте...", 0xa, 0 ; игроку, который не ходит
    msg_bad db "Неверный ход! Введите номер свободной клетки (1-9): ", 0 ; не цифра 1-9 или клетка занята
    msg_win db "Вы победили!", 0xa, 0
    msg_lose db "Вы проиграли.", 0xa, 0
    msg_draw db "Ничья.", 0xa, 0
    msg_left db "Соперник отключился, партия окончена.", 0xa, 0 ; соединение с другим игроком разорвано

    board db "123456789" ; клетки поля: свободная хранит свой номер, занятая - знак X или O
    lines db 0,1,2, 3,4,5, 6,7,8, 0,3,6, 1,4,7, 2,5,8, 0,4,8, 2,4,6 ; 8 выигрышных троек: строки, столбцы, диагонали
    sep_col db "|", 0 ; разделитель клеток в строке
    sep_row db 0xa, "---+---+---", 0xa, 0 ; разделитель строк поля
    sep_end db 0xa, 0xa, 0 ; после последней клетки - пустая строка
    after_cell dq sep_col, sep_col, sep_row, sep_col, sep_col, sep_row, sep_col, sep_col, sep_end ; что печатать после i-й клетки

    server_addr sockaddr_in 0 ; INADDR_ANY - принимаем подключения на всех сетевых интерфейсах
    addrlen = $ - server_addr ; длина структуры адреса (16 байт)

    sigchld_act dq 0, 2, 0, 0 ; sigaction ядра: обработчик SIG_DFL, флаги SA_NOCLDWAIT, restorer, маска

section '.bss' writable
    packet rb MSG_SIZE ; пакет клиенту: байт команды + текст
    text rb MSG_SIZE ; текст поля вместе с сообщением под ним
    move rb MSG_SIZE ; пакет от клиента со строкой хода

section '.text' executable
    _start:
        mov rdi, 17 ; SIGCHLD - сигнал родителю о завершении дочернего процесса
        mov rsi, sigchld_act ; SA_NOCLDWAIT: ядро само убирает завершённые партии, зомби не остаются
        xor rdx, rdx ; старое действие не нужно - NULL
        mov r10, 8 ; размер маски сигналов в байтах (4-й аргумент syscall идёт в r10)
        mov rax, 13 ; sys_rt_sigaction
        syscall

        mov rdi, 2 ; AF_INET - IPv4
        mov rsi, 1 ; SOCK_STREAM - поток с установкой соединения
        mov rdx, 6 ; TCP
        mov rax, 41 ; sys_socket
        syscall
        cmp rax, 0 ; при ошибке возвращается -errno
        jl .error
        mov r14, rax ; r14 = дескриптор слушающего сокета

        mov rdi, r14 ; какой сокет связываем
        mov rsi, server_addr ; адрес и порт сервера
        mov rdx, addrlen ; длина структуры адреса
        mov rax, 49 ; sys_bind - связываем сокет с портом
        syscall
        cmp rax, 0
        jl .error ; порт уже занят

        mov rdi, r14
        mov rsi, 10 ; длина очереди ожидающих подключений
        mov rax, 50 ; sys_listen - сокет становится пассивным
        syscall
        cmp rax, 0
        jl .error

        mov rsi, msg_start
        call print_str ; сервер готов

    .main_loop: ; каждая пара подключившихся клиентов играет отдельную партию
        mov rdi, r14 ; принимаем подключения на слушающем сокете
        xor rsi, rsi ; адрес клиента не нужен - NULL
        xor rdx, rdx ; длина адреса тоже NULL
        mov rax, 43 ; sys_accept - ждём первого игрока
        syscall
        cmp rax, 0
        jl .main_loop ; ошибка приёма - ждём следующего клиента
        mov r12, rax ; r12 = сокет игрока X
        mov rsi, msg_x_joined
        call print_str ; отмечаем подключение в журнале сервера

    .accept_o:
        mov rdi, r14
        xor rsi, rsi
        xor rdx, rdx
        mov rax, 43 ; sys_accept - ждём второго игрока
        syscall
        cmp rax, 0
        jl .accept_o ; ошибка - игрок X продолжает ждать соперника
        mov r13, rax ; r13 = сокет игрока O
        mov rsi, msg_o_joined
        call print_str

        mov rax, 57 ; sys_fork - партия идёт в дочернем процессе, родитель сразу ждёт новых игроков
        syscall
        cmp rax, 0
        je game ; rax = 0 - мы в дочернем процессе

        mov rdi, r12 ; копии сокетов игроков родителю не нужны
        mov rax, 3 ; sys_close - иначе соединение не закроется, когда партия кончится
        syscall
        mov rdi, r13
        mov rax, 3 ; sys_close
        syscall
        jmp .main_loop ; ждём следующую пару игроков

    .error:
        mov rsi, msg_error
        call print_str
        call exit

; Партия в дочернем процессе
; r12 - сокет ходящего игрока, r13 - сокет соперника, bl - знак ходящего, r15 - число сделанных ходов
game:
    mov rdi, r14 ; слушающий сокет нужен только родителю
    mov rax, 3 ; sys_close
    syscall

    mov rdi, r12 ; игроку X
    mov al, MSG_TEXT ; только вывести текст
    mov rsi, msg_you_x
    call send_text ; сообщаем игрокам их знаки
    mov rdi, r13 ; игроку O, al не изменился
    mov rsi, msg_you_o
    call send_text

    mov bl, 'X' ; первым ходит X
    xor r15, r15 ; ходов ещё не было

    .turn:
        mov rdi, r13 ; сопернику
        mov al, MSG_TEXT
        mov rsi, msg_wait
        call send_board ; поле и просьба подождать
        mov rdi, r12 ; ходящему
        mov al, MSG_TURN ; клиент должен прислать ход
        mov rsi, msg_turn
        call send_board ; поле и запрос хода

    .read_move:
        mov rdi, r12
        mov rsi, move
        call recv_msg ; ждём ход от ходящего игрока
        cmp rax, 0
        jle .left ; соединение с ним разорвано

        xor rax, rax ; старшие байты rax должны быть нулями - заполним только al
        mov al, [move] ; первый символ введённой строки
        cmp byte [move + 1], 0 ; ход - ровно один символ
        jne .bad_move
        sub al, '1' ; '1'..'9' -> номер клетки 0..8
        cmp rax, 8 ; беззнаковое сравнение: символы меньше '1' после вычитания дают числа > 8
        ja .bad_move
        mov cl, [move] ; введённая цифра
        cmp [board + rax], cl ; свободная клетка хранит свой номер, иначе она занята
        jne .bad_move
        mov [board + rax], bl ; ставим знак игрока
        inc r15 ; ещё один ход сделан

        call check_win
        cmp rax, 1 ; есть три одинаковых знака в ряд
        je .win
        cmp r15, 9 ; поле заполнено, а победителя нет
        je .draw

        xchg r12, r13 ; ход переходит к сопернику
        xor bl, 'X' xor 'O' ; X <-> O
        jmp .turn

    .bad_move:
        mov rdi, r12
        mov al, MSG_TURN ; снова ждём ход
        mov rsi, msg_bad
        call send_text ; просим повторить ход, поле не изменилось
        jmp .read_move

    .win:
        mov rdi, r12 ; последним ходил победитель
        mov al, MSG_END ; клиенты завершатся после вывода
        mov rsi, msg_win
        call send_board
        mov rdi, r13 ; проигравший
        mov rsi, msg_lose
        call send_board
        jmp .finish

    .draw:
        mov rdi, r12
        mov al, MSG_END
        mov rsi, msg_draw
        call send_board
        mov rdi, r13 ; al и rsi функция не меняет - то же сообщение второму игроку
        call send_board
        jmp .finish

    .left:
        mov rdi, r13 ; оставшемуся игроку
        mov al, MSG_END
        mov rsi, msg_left
        call send_text

    .finish: ; клиенты закрывают соединение первыми - TIME_WAIT остаётся у них, и порт сервера сразу свободен
        mov rdi, r12
        mov rsi, move
        call recv_msg ; вернёт 0, когда клиент закроет сокет
        mov rdi, r13
        call recv_msg
        mov rsi, msg_game_over
        call print_str
        call exit ; сокеты игроков закроет ядро

; Функция отправки игроку сообщения
; Вход: rdi - дескриптор сокета игрока, al - команда клиенту, rsi - текст сообщения
send_text:
    push rsi
    push rdi
    mov [packet], al ; первый байт пакета - команда клиенту
    mov rdi, packet + 1 ; за ним - текст для вывода
    call copy_str ; копируем сообщение вместе с завершающим нулём
    pop rdi ; сокет игрока
    mov rsi, packet
    call send_msg ; отправляем пакет фиксированной длины
    pop rsi
    ret

; Функция отправки игроку поля и сообщения под ним
; Вход: те же, что у send_text
send_board:
    push rsi
    push rdi
    mov rdi, text ; собираем текст: поле + сообщение
    call append_board ; рисуем поле, rdi - на завершающем нуле
    call copy_str ; дописываем сообщение
    pop rdi
    mov rsi, text ; отправляем собранный текст
    call send_text
    pop rsi
    ret

; Функция дописывания поля в виде текста
; Вход: rdi - куда писать
; Выход: rdi указывает на завершающий ноль (как после copy_str)
append_board:
    push rax
    push rcx
    push rsi
    mov byte [rdi], 0xa ; пустая строка отделяет новое поле от прошлого вывода
    inc rdi
    xor rcx, rcx ; rcx = номер клетки
    .cell:
        mov byte [rdi], ' ' ; клетка выводится как " X "
        mov al, [board + rcx] ; знак игрока или номер свободной клетки
        mov [rdi + 1], al
        mov byte [rdi + 2], ' '
        add rdi, 3
        mov rsi, [after_cell + rcx*8] ; разделитель после этой клетки
        call copy_str ; rdi - на конце текста
        inc rcx
        cmp rcx, 9 ; все 9 клеток
        jb .cell
    pop rsi
    pop rcx
    pop rax
    ret

; Функция проверки победы
; Выход: rax = 1 - есть три одинаковых знака в ряд, иначе rax = 0
; Свободные клетки хранят разные цифры, поэтому три равных символа - это всегда X или O
check_win:
    push rbx
    push rcx
    xor rbx, rbx ; старшие байты rbx - нули, индекс клетки кладём в bl
    xor rcx, rcx ; rcx = смещение тройки в таблице lines
    .line:
        mov bl, [lines + rcx] ; первая клетка тройки
        mov al, [board + rbx]
        mov bl, [lines + rcx + 1] ; вторая
        cmp al, [board + rbx]
        jne .next
        mov bl, [lines + rcx + 2] ; третья
        cmp al, [board + rbx]
        je .win ; все три совпали
    .next:
        add rcx, 3 ; следующая тройка
        cmp rcx, 24 ; 8 троек по 3 байта
        jb .line
    xor rax, rax ; выигрышной тройки нет
    jmp .done
    .win:
        mov rax, 1
    .done:
        pop rcx
        pop rbx
        ret
