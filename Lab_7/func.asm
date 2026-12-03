;; func.asm - библиотека функций для Lab_7

; Функция вывода строки
; Вход: rsi - адрес начала строки
print_str:
    push rax
    push rdi
    push rdx
    push rcx
    push r11
    mov rax, rsi
    call len_str ; rax = длина строки
    mov rdx, rax ; сколько байт выводить
    mov rax, 1 ; sys_write
    mov rdi, 1 ; stdout
    syscall
    pop r11
    pop rcx
    pop rdx
    pop rdi
    pop rax
    ret

; Функция перевода строки (выводит '\n')
new_line:
    push rax
    push rdi
    push rsi
    push rdx
    push rcx
    push r11
    push 0xA ; символ перевода строки кладём в стек - он и будет буфером для write
    mov rdi, 1 ; stdout
    mov rsi, rsp ; адрес символа
    mov rdx, 1 ; 1 байт
    mov rax, 1 ; sys_write
    syscall
    pop rax ; убираем символ из стека
    pop r11
    pop rcx
    pop rdx
    pop rsi
    pop rdi
    pop rax
    ret

; Функция вывода участка памяти (строки без завершающего нуля)
; Вход: rsi - адрес начала, rdi - адрес байта после конца
; Удобна вместе с append_num/copy_str: строка собирается в буфере и выводится ОДНИМ write,
; поэтому строки параллельно работающих процессов не перемешиваются посимвольно
write_buf:
    push rax
    push rcx
    push rdx
    push rdi
    push r11
    mov rdx, rdi
    sub rdx, rsi ; длина = конец - начало
    mov rdi, 1 ; stdout
    mov rax, 1 ; sys_write
    syscall
    pop r11
    pop rdi
    pop rdx
    pop rcx
    pop rax
    ret

;; ===================== Ввод =====================

; Функция ввода строки с клавиатуры одним вызовом read
; Вход: rsi - буфер не меньше 256 байт
; Выход: rax = длина строки (без '\n'), строка в буфере завершена нулём;
;        rax = -1 - конец ввода (Ctrl+D) или ошибка чтения, буфер не изменяется
; Терминал отдаёт read ровно одну строку. При вводе через конвейер (echo ... | prog) один read может
; захватить сразу несколько строк - тогда берётся только первая, остальные отбрасываются.
input_keyboard:
    push rcx
    push rdx
    push rdi
    push r11
    mov rax, 0 ; sys_read
    mov rdi, 0 ; stdin
    mov rdx, 255 ; оставляем 1 байт под завершающий ноль
    syscall
    cmp rax, 0 ; 0 - конец ввода, < 0 - ошибка (-errno)
    jle .eof
    xor rcx, rcx ; rcx = индекс символа
    .find_nl:
        cmp rcx, rax ; ищем '\n' только среди прочитанных байт
        je .no_nl ; '\n' нет - строка длиннее буфера или Ctrl+D нажат посреди строки
        cmp byte [rsi + rcx], 0xA
        je .terminate
        inc rcx
        jmp .find_nl
    .no_nl:
        cmp rax, 255 ; буфер заполнен целиком - строка не поместилась
        jne .terminate
        call skip_line ; выбрасываем её остаток, иначе он придёт следующим read как новая строка
    .terminate:
        mov byte [rsi + rcx], 0 ; '\n' (или байт после строки) заменяем нулём
        mov rax, rcx ; длина строки
        jmp .done
    .eof:
        mov rax, -1
    .done:
        pop r11
        pop rdi
        pop rdx
        pop rcx
        ret

; Вспомогательная функция для input_keyboard: дочитывает stdin до конца текущей строки
; Читает кусками по 64 байта во временный буфер в стеке, пока не встретит '\n' или конец ввода
skip_line:
    push rax
    push rcx
    push rdx
    push rdi
    push rsi
    push r11
    sub rsp, 64 ; временный буфер
    .read:
        mov rax, 0 ; sys_read
        mov rdi, 0 ; stdin
        mov rsi, rsp
        mov rdx, 64
        syscall
        cmp rax, 0 ; конец ввода или ошибка - дочитывать нечего
        jle .done
        xor rcx, rcx
    .scan:
        cmp byte [rsp + rcx], 0xA ; нашли конец строки
        je .done
        inc rcx
        cmp rcx, rax
        jb .scan
        jmp .read ; в этом куске '\n' нет - читаем следующий
    .done:
        add rsp, 64
        pop r11
        pop rsi
        pop rdi
        pop rdx
        pop rcx
        pop rax
        ret

;; ===================== Строки =====================

; Функция вычисления длины строки
; Вход: rax - адрес начала строки
; Выход: rax - длина строки
len_str:
    push rdx
    mov rdx, rax
    .iter:
        cmp byte [rax], 0
        je .next
        inc rax
        jmp .iter
    .next:
        sub rax, rdx
        pop rdx
        ret

; Функция копирования строки
; Вход: rsi - откуда (строка с нулём на конце), rdi - куда
; Выход: строка скопирована вместе с нулём, rdi указывает на скопированный ноль
;        (удобно дописывать следующую строку: следующий copy_str затрёт этот ноль)
copy_str:
    push rax
    push rsi
    .l1:
        mov al, byte [rsi]
        mov byte [rdi], al
        cmp al, 0 ; скопировали завершающий ноль - конец
        je .l2
        inc rsi
        inc rdi
        jmp .l1
    .l2:
        pop rsi
        pop rax
        ret

; Функция сравнения строк
; Вход: rsi, rdi - адреса двух строк, оканчивающихся нулём
; Выход: rax = 1, если строки равны, иначе rax = 0
str_equal:
    push rsi
    push rdi
    push rbx
    .cmp_loop:
        mov al, [rsi] ; символ первой строки
        mov bl, [rdi] ; символ второй строки
        cmp al, bl ; различаются - строки не равны
        jne .not_equal
        cmp al, 0 ; обе строки кончились одновременно - равны
        je .equal
        inc rsi
        inc rdi
        jmp .cmp_loop
    .equal:
        mov rax, 1
        jmp .done
    .not_equal:
        xor rax, rax
    .done:
        pop rbx
        pop rdi
        pop rsi
        ret

;; ===================== Числа =====================

; Функция перевода строки в число (читает цифры до первого нецифрового символа)
; Вход: rsi - адрес начала строки
; Выход: rax - неотрицательное число
str_number:
    push rbx
    push rcx
    push rdx ; mul записывает старшую часть произведения в rdx - сохраняем его для вызывающего кода
    xor rax, rax
    xor rcx, rcx ; rcx = индекс символа
    .loop:
        xor rbx, rbx ; обнуляем rbx целиком: mov bl меняет только младший байт, старшие должны быть нулями
        mov bl, byte [rsi + rcx] ; очередной символ
        cmp bl, '0' ; беззнаковые сравнения: байты UTF-8 (>= 0x80) - тоже не цифры
        jb .finished
        cmp bl, '9'
        ja .finished
        sub bl, '0' ; символ -> цифра
        mov rdx, 10 ; множитель
        mul rdx ; rdx:rax = rax * 10 (старшая часть в rdx не нужна, число помещается в rax)
        add rax, rbx ; rax = rax * 10 + цифра
        inc rcx
        jmp .loop
    .finished:
        pop rdx
        pop rcx
        pop rbx
        ret

; Функция дописывания неотрицательного числа в десятичном виде (без завершающего нуля)
; Вход: rax - число, rdi - куда писать
; Выход: rdi указывает на байт после последней цифры
append_num:
    push rax
    push rbx
    push rcx
    push rdx
    mov rbx, 10
    xor rcx, rcx ; rcx = количество цифр
    .div:
        xor rdx, rdx
        div rbx ; цифры получаются с конца
        push rdx ; поэтому складываем их в стек
        inc rcx
        cmp rax, 0 ; цикл с постусловием - у нуля одна цифра
        jne .div
    .put:
        pop rdx ; достаём цифры в правильном порядке
        add dl, '0' ; цифра -> ASCII-код
        mov [rdi], dl
        inc rdi
        dec rcx
        jnz .put
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; Функция перевода числа в строку
; Вход: rax - неотрицательное число, rsi - адрес буфера (не меньше 21 байта)
; Выход: в буфере строка с цифрами и нулём на конце
number_str:
    push rdi
    mov rdi, rsi
    call append_num ; пишем цифры, rdi - за последней
    mov byte [rdi], 0 ; завершаем строку
    pop rdi
    ret

;; ===================== Завершение =====================

; Функция завершения процесса с кодом 0
exit:
    mov rax, 60 ; sys_exit
    mov rdi, 0
    syscall
