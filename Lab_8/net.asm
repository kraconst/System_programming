;; net.asm - общий для сервера и клиента протокол обмена и функции работы с сокетом

MSG_SIZE = 256 ; длина любого сообщения: TCP передаёт поток байтов без границ, поэтому все сообщения одной длины
MSG_TEXT = 0 ; команда клиенту в первом байте пакета сервера: только вывести текст
MSG_TURN = 1 ; вывести текст и отправить серверу ход
MSG_END = 2 ; вывести текст и завершить игру

; Структура адреса сокета IPv4 (16 байт), ip - адрес в виде dd
struc sockaddr_in ip
{
    .sin_family dw 2 ; AF_INET - IPv4
    .sin_port dw 0x03D9 ; порт 55555 = 0xD903 в сетевом порядке байтов (big-endian): в памяти D9 03
    .sin_addr dd ip ; IP-адрес, байты лежат в памяти слева направо
    .sin_zero dq 0 ; дополнение структуры до 16 байт
}

; Функция отправки сообщения
; Вход: rdi - дескриптор сокета, rsi - буфер длиной MSG_SIZE
send_msg:
    push rax
    push rcx
    push rdx
    push r11
    mov rdx, MSG_SIZE ; всегда отправляем ровно MSG_SIZE байт
    mov rax, 1 ; sys_write - сокет является файловым дескриптором
    syscall
    pop r11
    pop rdx
    pop rcx
    pop rax
    ret

; Функция приёма сообщения
; Вход: rdi - дескриптор сокета, rsi - буфер длиной MSG_SIZE
; Выход: rax = MSG_SIZE - сообщение принято целиком, rax <= 0 - соединение закрыто или ошибка
recv_msg:
    push rcx
    push rdx
    push rsi
    push r11
    mov rdx, MSG_SIZE ; сколько байт ещё нужно принять
    .read:
        mov rax, 0 ; sys_read
        syscall ; read может вернуть только часть сообщения
        cmp rax, 0
        jle .done ; 0 - собеседник закрыл соединение, < 0 - ошибка
        add rsi, rax ; остаток дочитываем следом за принятыми байтами
        sub rdx, rax
        jnz .read ; сообщение ещё не принято целиком
    mov rax, MSG_SIZE
    .done:
        pop r11
        pop rsi
        pop rdx
        pop rcx
        ret
