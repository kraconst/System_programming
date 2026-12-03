format elf64
public _start

include 'func.asm' ; библиотека функций

COUNT = 889 ; количество случайных чисел (вариант 14)
MAX_RAND = 1000 ; числа берутся из диапазона [0, MAX_RAND - 1]
NUM_PROC = 4 ; количество дочерних процессов - по одному на каждое действие варианта
ARR_SIZE = COUNT * 8 ; размер массива в байтах: каждое число хранится в 8-байтовой ячейке
PROT_RW = 0x3 ; PROT_READ | PROT_WRITE - память доступна на чтение и запись
MAP_SHARED_ANON = 0x21 ; MAP_SHARED | MAP_ANONYMOUS - память без файла, общая для родителя и всех потомков после fork
PER_LINE = 20 ; сколько чисел массива выводить в одной строке

section '.data' writable
    urandom db "/dev/urandom", 0 ; источник случайных байтов ядра
    msg_array db "Массив из 889 случайных чисел [0..999]:", 0xa, 0 ; заголовок перед выводом массива
    msg_mmap_err db "Ошибка: не удалось выделить память (mmap)", 0xa, 0 ; mmap вернул код ошибки
    msg_rand_err db "Ошибка: не удалось прочитать /dev/urandom", 0xa, 0 ; open или read завершились неудачно
    msg_fork_err db "Ошибка: не удалось создать процесс (fork)", 0xa, 0 ; fork вернул отрицательное значение
    msg_proc db "Процесс ", 0 ; начало строки результата, далее pid
    msg_sep db ": ", 0 ; разделитель между pid и названием действия
    msg_q db "0.75 квантиль = ", 0 ; действие 1
    msg_5 db "количество чисел, кратных пяти = ", 0 ; действие 2
    msg_3 db "количество чисел, сумма цифр которых кратна 3 = ", 0 ; действие 3
    msg_d db "наиболее часто встречающаяся цифра = ", 0 ; действие 4
    msg_done db "Все дочерние процессы завершены, родитель завершает работу", 0xa, 0 ; финальное сообщение родителя
    tasks dq task_quantile, task_mult5, task_sum3, task_digit ; таблица переходов: i-й ребёнок выполняет tasks[i]

section '.bss' writable
    address rq 1 ; адрес общей области памяти с массивом (результат mmap)
    sorted rq COUNT ; личная копия массива для сортировки: .bss после fork у каждого процесса своя (копирование при записи)
    digits rq 10 ; счётчики появлений цифр 0..9 (в .bss изначально нули)
    line rb 512 ; строка вывода целиком - печатается одним write (write_buf), чтобы строки разных процессов не перемешались
    status rd 1 ; статус завершения ребёнка для wait4

section '.text' executable
    _start:
        ; выделяем анонимное разделяемое отображение под массив
        mov rdi, 0 ; адрес выбирает ядро
        mov rsi, ARR_SIZE ; размер области (ядро округлит вверх до размера страницы 4096)
        mov rdx, PROT_RW ; чтение и запись
        mov r10, MAP_SHARED_ANON ; 4-й аргумент syscall передаётся в r10 (rcx портится инструкцией syscall)
        mov r8, -1 ; дескриптор файла: для анонимного отображения -1
        mov r9, 0 ; смещение в файле - 0
        mov rax, 9 ; sys_mmap
        syscall
        cmp rax, 0 ; ошибка возвращается как -errno (от -4095 до -1)
        jl .mmap_failed
        mov [address], rax ; сохраняем адрес массива - после fork он одинаков во всех процессах

        ; заполняем массив случайными байтами из /dev/urandom
        mov rdi, urandom ; имя файла
        mov rsi, 0 ; O_RDONLY
        mov rax, 2 ; sys_open
        syscall
        cmp rax, 0
        jl .rand_failed
        mov r8, rax ; r8 = дескриптор /dev/urandom

        mov rdi, r8 ; читаем из /dev/urandom
        mov rsi, [address] ; сразу в общую память
        mov rdx, ARR_SIZE ; COUNT восьмибайтовых случайных чисел
        mov rax, 0 ; sys_read
        syscall
        mov r9, rax ; запоминаем результат чтения

        mov rdi, r8 ; закрываем /dev/urandom
        mov rax, 3 ; sys_close
        syscall
        cmp r9, ARR_SIZE ; должны прочитать ровно ARR_SIZE байт (до 32 МБ urandom отдаёт за один read)
        jne .rand_failed

        ; приводим каждое 64-битное случайное число к диапазону [0, MAX_RAND - 1]
        mov rsi, [address] ; rsi = начало массива
        xor rcx, rcx ; rcx = индекс элемента
        mov rbx, MAX_RAND ; делитель
    .reduce:
        mov rax, [rsi + rcx*8] ; случайное беззнаковое 64-битное число
        xor rdx, rdx ; обнуляем старшую часть делимого rdx:rax
        div rbx ; беззнаковое деление: остаток в rdx от 0 до MAX_RAND - 1
        mov [rsi + rcx*8], rdx ; записываем остаток вместо исходного числа
        inc rcx
        cmp rcx, COUNT
        jb .reduce

        ; выводим массив по PER_LINE чисел в строке (до fork, чтобы он не перемешался с выводом детей)
        mov rsi, msg_array
        call print_str
        mov rsi, [address]
        xor rcx, rcx ; rcx = индекс очередного числа
    .print_row:
        mov rdi, line ; начинаем новую строку
        xor rbx, rbx ; rbx = сколько чисел уже в строке
    .print_num:
        mov rax, [rsi + rcx*8] ; очередное число
        call append_num ; дописываем его цифры в line
        mov byte [rdi], ' ' ; разделитель
        inc rdi
        inc rcx
        inc rbx
        cmp rcx, COUNT ; массив кончился - выводим последнюю неполную строку
        je .flush_row
        cmp rbx, PER_LINE ; строка заполнена
        jb .print_num
    .flush_row:
        mov byte [rdi - 1], 0xa ; последний пробел заменяем переводом строки
        push rsi ; rsi - адрес массива, он нужен для следующих строк
        mov rsi, line
        call write_buf ; печатаем строку line..rdi одним вызовом
        pop rsi
        cmp rcx, COUNT
        jb .print_row
        call new_line ; пустая строка перед результатами

        ; запускаем дочерние процессы, каждый выполняет своё действие над общим массивом
        xor r12, r12 ; r12 = номер действия (индекс в таблице tasks)
        xor r13, r13 ; r13 = сколько детей реально создано
    .fork_loop:
        mov rax, 57 ; sys_fork
        syscall
        cmp rax, 0
        je .child ; rax = 0 - мы в дочернем процессе
        jl .fork_failed ; rax < 0 - процесс не создан
        inc r13 ; в родителе rax = pid ребёнка, учитываем его
        jmp .fork_next
    .fork_failed:
        mov rsi, msg_fork_err
        call print_str
    .fork_next:
        inc r12 ; следующее действие
        cmp r12, NUM_PROC
        jb .fork_loop

        ; родитель ждёт завершения всех созданных детей
    .wait_loop:
        cmp r13, 0 ; все дети дождались
        je .all_done
        mov rdi, -1 ; pid = -1 - ждать любого дочернего процесса
        mov rsi, status ; сюда запишется статус
        xor rdx, rdx ; options = 0 - блокирующее ожидание
        xor r10, r10 ; rusage = NULL
        mov rax, 61 ; sys_wait4 - заодно ядро удаляет запись о ребёнке, и он не остаётся зомби
        syscall
        cmp rax, 0 ; ошибка (например, ECHILD - детей больше нет)
        jl .all_done
        dec r13 ; ещё один ребёнок завершился
        jmp .wait_loop

    .all_done:
        mov rdi, [address] ; освобождаем общую память
        mov rsi, ARR_SIZE
        mov rax, 11 ; sys_munmap
        syscall
        mov rsi, msg_done
        call print_str
        call exit

    .child:
        jmp qword [tasks + r12*8] ; r12 скопировался при fork, по нему ребёнок узнаёт своё действие

    .mmap_failed:
        mov rsi, msg_mmap_err
        call print_str
        call exit

    .rand_failed:
        mov rsi, msg_rand_err
        call print_str
        call exit

; Действие 1: 0.75 квантиль (линейная интерполяция, как numpy.quantile)
; позиция в отсортированном массиве p = 0.75 * (COUNT - 1) = 3 * (COUNT - 1) / 4
task_quantile:
    ; копируем массив в личную память: сортировать общий массив нельзя - его одновременно читают другие процессы
    mov rsi, [address]
    xor rcx, rcx
    .copy:
        mov rax, [rsi + rcx*8]
        mov [sorted + rcx*8], rax
        inc rcx
        cmp rcx, COUNT
        jb .copy

    ; сортировка вставками по возрастанию
    mov rcx, 1 ; rcx = индекс вставляемого элемента
    .outer:
        cmp rcx, COUNT
        jae .sorted
        mov rax, [sorted + rcx*8] ; rax = вставляемое значение
        mov rdx, rcx ; rdx = позиция, куда его поставить
    .inner:
        cmp rdx, 0 ; дошли до начала массива
        je .insert
        mov rbx, [sorted + rdx*8 - 8] ; соседний слева элемент
        cmp rbx, rax ; левый не больше вставляемого - место найдено
        jbe .insert
        mov [sorted + rdx*8], rbx ; сдвигаем больший элемент вправо
        dec rdx
        jmp .inner
    .insert:
        mov [sorted + rdx*8], rax ; ставим значение на найденное место
        inc rcx
        jmp .outer

    .sorted:
        mov rax, (COUNT - 1) * 3 ; числитель позиции: p = (COUNT - 1) * 3 / 4, константа считается при ассемблировании
        xor rdx, rdx
        mov rbx, 4
        div rbx ; rax = целая часть позиции k, rdx = дробная часть в четвертях r
        mov r8, rdx ; r8 = r
        mov rcx, rax ; rcx = k
        mov rax, [sorted + rcx*8] ; результат = sorted[k], если позиция целая
        cmp r8, 0 ; для 889 чисел p = 666 ровно, интерполяция не нужна
        je .print
        mov r9, rax ; r9 = sorted[k], rax понадобится для mul и div
        mov rax, [sorted + rcx*8 + 8] ; иначе берём соседний элемент sorted[k + 1]
        sub rax, r9 ; разность соседей (>= 0, массив отсортирован)
        mul r8 ; rax = (sorted[k+1] - sorted[k]) * r, rdx = старшая часть (здесь 0)
        add rax, 2 ; + 2 для округления к ближайшему целому при делении на 4
        xor rdx, rdx ; обнуляем старшую часть делимого перед div
        mov rbx, 4
        div rbx ; rax = ((sorted[k+1] - sorted[k]) * r + 2) / 4
        add rax, r9 ; sorted[k] + (sorted[k+1] - sorted[k]) * r / 4
    .print:
        mov rsi, msg_q
        call print_result ; печатаем результат одной строкой
        call exit ; ребёнок завершает работу

; Действие 2: количество чисел, кратных пяти
task_mult5:
    mov rsi, [address] ; общий массив только читаем
    xor rcx, rcx ; индекс
    xor r8, r8 ; r8 = счётчик
    mov rbx, 5 ; делитель
    .loop:
        mov rax, [rsi + rcx*8]
        xor rdx, rdx
        div rbx ; остаток от деления на 5 в rdx
        cmp rdx, 0
        jne .next ; не кратно - пропускаем
        inc r8 ; кратно пяти
    .next:
        inc rcx
        cmp rcx, COUNT
        jb .loop
    mov rax, r8
    mov rsi, msg_5
    call print_result
    call exit

; Действие 3: количество чисел, сумма цифр которых кратна 3
task_sum3:
    mov rsi, [address]
    xor rcx, rcx ; индекс
    xor r8, r8 ; r8 = счётчик
    mov rbx, 10 ; основание системы счисления
    .loop:
        mov rax, [rsi + rcx*8] ; текущее число
        xor r9, r9 ; r9 = сумма его цифр
    .digit:
        xor rdx, rdx
        div rbx ; rdx = последняя цифра, rax = число без неё
        add r9, rdx ; добавляем цифру к сумме
        cmp rax, 0 ; цифры кончились
        jne .digit
        mov rax, r9 ; проверяем сумму цифр на кратность 3
        xor rdx, rdx
        mov r10, 3
        div r10
        cmp rdx, 0
        jne .next
        inc r8 ; сумма цифр кратна 3
    .next:
        inc rcx
        cmp rcx, COUNT
        jb .loop
    mov rax, r8
    mov rsi, msg_3
    call print_result
    call exit

; Действие 4: наиболее часто встречающаяся цифра в записи всех чисел массива
; (при равенстве частот выбирается меньшая цифра; число 0 даёт одну цифру 0)
task_digit:
    mov rsi, [address]
    xor rcx, rcx ; индекс
    mov rbx, 10
    .loop:
        mov rax, [rsi + rcx*8] ; текущее число
    .digit:
        xor rdx, rdx
        div rbx ; rdx = очередная цифра
        inc qword [digits + rdx*8] ; увеличиваем счётчик этой цифры
        cmp rax, 0 ; цикл с постусловием - у нуля тоже считается одна цифра
        jne .digit
        inc rcx
        cmp rcx, COUNT
        jb .loop

    xor rax, rax ; rax = лучшая цифра (пока 0)
    mov r8, [digits] ; r8 = её частота
    mov rcx, 1 ; перебираем цифры 1..9
    .find_max:
        mov rdx, [digits + rcx*8]
        cmp rdx, r8 ; строго больше - при равенстве остаётся меньшая цифра
        jbe .skip
        mov r8, rdx ; новый максимум частоты
        mov rax, rcx ; и соответствующая цифра
    .skip:
        inc rcx
        cmp rcx, 10
        jb .find_max
    mov rsi, msg_d
    call print_result
    call exit

; Функция вывода результата ребёнка
; Вход: rsi - название действия, rax - значение
; Строка "Процесс <pid>: <название><значение>\n" собирается в line (copy_str, append_num) и выводится ОДНИМ write,
; поэтому строки параллельно работающих процессов не перемешиваются посимвольно
print_result:
    push rax ; сохраняем значение, syscall getpid затрёт rax
    push rsi ; и название действия
    mov rdi, line ; собираем строку с начала буфера
    mov rsi, msg_proc
    call copy_str ; "Процесс "
    mov rax, 39 ; sys_getpid - показываем, что результаты печатают разные процессы
    syscall
    call append_num ; pid
    mov rsi, msg_sep
    call copy_str ; ": "
    pop rsi
    call copy_str ; название действия
    pop rax
    call append_num ; значение
    mov byte [rdi], 0xa ; перевод строки (затирает ноль, оставленный copy_str)
    inc rdi
    mov rsi, line
    call write_buf ; печатаем всю строку разом
    ret
