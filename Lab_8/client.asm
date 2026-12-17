format elf64
public _start

include '../Lab_7/func.asm' ; библиотека функций из 7-й лабы
include 'net.asm' ; протокол и функции обмена сообщениями

section '.data' writable
    msg_conn_err db "Ошибка: не удалось подключиться к серверу", 0xa, 0 ; сервер не запущен или недоступен
    msg_connected db "Подключение установлено, ожидание соперника...", 0xa, 0 ; сервер ждёт второго игрока
    msg_lost db "Соединение с сервером разорвано", 0xa, 0 ; read вернул 0 до конца партии

    msg_you_x db "Соперник найден! Вы играете за X.", 0xa, 0 ; знак первого игрока
    msg_you_o db "Соперник найден! Вы играете за O.", 0xa, 0 ; знак второго игрока
    msg_turn db "Ваш ход, введите номер свободной клетки (1-9): ", 0 ; без '\n' - ввод в той же строке
    msg_wait db "Ход соперника, ожидайте...", 0xa, 0 ; игроку, который не ходит
    msg_bad db "Неверный ход! Введите номер свободной клетки (1-9): ", 0 ; не цифра 1-9 или клетка занята
    msg_win db "Вы победили!", 0xa, 0
    msg_lose db "Вы проиграли.", 0xa, 0
    msg_draw db "Ничья.", 0xa, 0
    msg_left db "Соперник отключился, партия окончена.", 0xa, 0 ; соединение с другим игроком разорвано

    ; Адреса строк в порядке команд из net.asm
    messages dq msg_you_x, msg_you_o, msg_bad, msg_left, msg_wait, msg_turn, msg_win, msg_lose, msg_draw
    sep_col db "|", 0 ; разделитель клеток в строке
    sep_row db 0xa, "---+---+---", 0xa, 0 ; разделитель строк поля
    sep_end db 0xa, 0xa, 0 ; после последней клетки - пустая строка
    after_cell dq sep_col, sep_col, sep_row, sep_col, sep_col, sep_row, sep_col, sep_col, sep_end ; что печатать после i-й клетки

    server_addr sockaddr_in 0x0100007F ; по умолчанию 127.0.0.1: в памяти байты 7F 00 00 01
    addrlen = $ - server_addr ; длина структуры адреса (16 байт)

section '.bss' writable
    packet rb 1 ; команда сервера
    board rb BOARD_SIZE ; остальные 9 байт пакета
    text rb 64 ; поле с разделителями и завершающим нулём
    input rb 256 ; строка хода (input_keyboard требует буфер не меньше 256 байт)

section '.text' executable
    _start:
        pop rcx ; argc
        cmp rcx, 2 ; IP сервера можно передать аргументом: ./client 192.168.1.10
        jb .connect ; без аргумента подключаемся к 127.0.0.1
        mov rsi, [rsp + 8] ; argv[1]
        call parse_ip ; записываем адрес в структуру сервера

    .connect:
        mov rdi, 2 ; AF_INET - IPv4
        mov rsi, 1 ; SOCK_STREAM - поток с установкой соединения
        mov rdx, 6 ; TCP
        mov rax, 41 ; sys_socket
        syscall
        cmp rax, 0 ; при ошибке возвращается -errno
        jl .conn_error
        mov r12, rax ; r12 = сокет клиента; bind не нужен - ядро само выдаст свободный порт

        mov rdi, r12 ; подключаем наш сокет
        mov rsi, server_addr ; к адресу и порту сервера
        mov rdx, addrlen
        mov rax, 42 ; sys_connect
        syscall
        cmp rax, 0
        jl .conn_error ; сервер не запущен или недоступен

        mov rsi, msg_connected
        call print_str

    .main_loop:
        mov rdi, r12
        mov rsi, packet
        call recv_msg ; ждём очередной пакет от сервера
        cmp rax, 0
        jle .lost ; сервер закрыл соединение
        xor rax, rax ; старшие байты rax должны быть нулями - это индекс в messages
        mov al, [packet] ; команда сервера
        cmp al, MSG_DRAW ; команды с большим номером не существует
        ja .lost
        cmp al, MSG_WAIT ; начиная с MSG_WAIT выводим поле перед сообщением
        jb .message
        mov rdi, text ; собираем поле в буфере
        call append_board
        mov rsi, text
        call print_str ; print_str и append_board не меняют rax - в нём всё ещё команда

    .message:
        mov rsi, [messages + rax*8] ; адрес строки по номеру команды
        call print_str
        cmp al, MSG_TURN ; сервер ждёт наш ход
        je .move
        cmp al, MSG_BAD ; повторный ввод без перерисовки
        je .move
        cmp al, MSG_LEFT ; соперник отключился
        je .close
        cmp al, MSG_WIN ; победа, поражение или ничья
        jae .close
        jmp .main_loop ; MSG_X, MSG_O, MSG_WAIT - просто ждём следующий пакет

    .move:
        mov rsi, input
        call input_keyboard ; строка без '\n', завершена нулём
        cmp rax, 0
        jl .close ; Ctrl+D - выходим, сервер увидит разрыв соединения
        mov rdi, r12
        mov rsi, input
        call send_msg ; проверку хода выполняет сервер
        jmp .main_loop ; ждём ответ сервера

    .lost:
        mov rsi, msg_lost
        call print_str
    .close:
        mov rdi, r12
        mov rax, 3 ; sys_close - закрываем соединение первыми, сервер получит 0 от read
        syscall
        call exit

    .conn_error:
        mov rsi, msg_conn_err
        call print_str
        call exit

; Функция разбора IPv4-адреса "a.b.c.d" в поле sin_addr структуры сервера
; Вход: rsi - строка с адресом
; Байты пишутся в память слева направо - это и есть сетевой порядок байтов
parse_ip:
    mov rdi, server_addr.sin_addr ; куда писать первый байт
    .octet:
        call str_number ; rax = число до первого нецифрового символа
        mov [rdi], al ; очередной байт адреса
        inc rdi
        cmp rdi, server_addr.sin_zero ; все 4 байта записаны
        je .done
    .skip:
        mov al, [rsi] ; пропускаем цифры числа и точку после него
        inc rsi
        cmp al, '.' ; дальше идёт следующее число
        je .octet
        cmp al, 0 ; строка кончилась раньше времени
        jne .skip
    .done:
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
        cmp rcx, BOARD_SIZE ; все 9 клеток
        jb .cell
    pop rsi
    pop rcx
    pop rax
    ret
