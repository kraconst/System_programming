format elf64
public _start

include '../Lab_7/func.asm' ; библиотека функций из 7-й лабы
include 'net.asm' ; протокол и функции обмена сообщениями

section '.data' writable
    msg_conn_err db "Ошибка: не удалось подключиться к серверу", 0xa, 0 ; сервер не запущен или недоступен
    msg_connected db "Подключение установлено, ожидание соперника...", 0xa, 0 ; сервер ждёт второго игрока
    msg_lost db "Соединение с сервером разорвано", 0xa, 0 ; read вернул 0 до конца партии

    server_addr sockaddr_in 0x0100007F ; по умолчанию 127.0.0.1: в памяти байты 7F 00 00 01
    addrlen = $ - server_addr ; длина структуры адреса (16 байт)

section '.bss' writable
    packet rb MSG_SIZE ; пакет от сервера: байт команды + текст
    input rb MSG_SIZE ; строка хода (input_keyboard требует буфер не меньше 256 байт)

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
        mov rsi, packet + 1 ; текст идёт после байта команды
        call print_str
        cmp byte [packet], MSG_TURN ; сервер ждёт наш ход
        je .move
        cmp byte [packet], MSG_END ; партия окончена
        je .close
        jmp .main_loop ; MSG_TEXT - просто ждём следующий пакет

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
