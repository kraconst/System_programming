format elf64
public _start

include '../Lab_7/func.asm' ; библиотека функций из 7-й лабы

EPS_COUNT = 7 ; исследуемые точности: 1e-1 ... 1e-7
DIGITS = 100000000 ; 10^8 - значения выводятся с 8 знаками после точки

section '.data' writable
    xs dq 0.1, 0.5, 1.0, 1.5, 2.0, 1000.0 ; значения x, для которых проверяется сходимость
    XS_COUNT = ($ - xs) / 8 ; количество значений x (по 8 байт на double)
    ten dd 10 ; делитель для перехода к следующей точности: FIDIV принимает целое из памяти

    msg_title db "cos(x) = (1 - 4x^2/pi^2)(1 - 4x^2/9pi^2)...(1 - 4x^2/(2n-1)^2pi^2)...", 0xa, 0xa, 0 ; исследуемое представление
    header db "  x   | точность |    cos(x)    | произведение | множителей", 0xa, 0 ; cos(x) - эталон, команда FCOS
    sep_eps db " |   1e-", 0 ; точность 10^-k выводится как 1e-k
    sep_cos db "   | ", 0 ; после точности - столбец cos(x)
    sep db "  | ", 0 ; разделитель остальных столбцов

section '.bss' writable
    x rq 1 ; текущее значение x (double)
    eps rq 1 ; текущая точность (double)
    cosx rq 1 ; эталонное значение cos(x)
    prod rq 1 ; произведение, достигшее точности eps
    odd rd 1 ; нечётное число 2k-1 для k-го множителя
    diff rq 1 ; погрешность |произведение - cos(x)| (double)
    tmp rq 1 ; целое для обмена между FPU и обычными регистрами
    line rb 128 ; строка таблицы, выводится одним write

section '.text' executable
    _start:
        finit ; сопроцессор в исходное состояние: стек FPU пуст
        mov rsi, msg_title
        call print_str
        mov rsi, header
        call print_str
        xor r12, r12 ; r12 = индекс текущего x

    .x_loop:
        mov rax, [xs + r12*8] ; копируем x побитово через rax
        mov [x], rax
        fld1 ; st0 = 1
        fstp [eps] ; eps = 1, стек снова пуст; перед первой строкой eps станет 1e-1
        mov r13, 1 ; r13 = k - показатель точности 10^-k

    .eps_loop:
        fld [eps] ; st0 = eps - предыдущая точность
        fidiv [ten] ; st0 = eps / 10 - следующая точность
        fstp [eps] ; eps = 10^-k, стек снова пуст
        call cos_prod ; rax = количество множителей, [prod] и [cosx] заполнены
        mov r14, rax ; append_num печатает rax - сохраняем количество множителей

        mov rdi, line ; собираем строку таблицы в буфере
        fld [x] ; st0 = x - число для append_float, она вытолкнет его из стека
        mov rbx, 100 ; x - с 2 знаками после точки
        call append_float
        mov rsi, sep_eps
        call copy_str ; rdi встаёт на скопированный ноль - следующая запись его затрёт
        mov rax, r13
        call append_num ; показатель k
        mov rsi, sep_cos
        call copy_str
        fld [cosx] ; st0 = cos(x) - эталон, его тоже вытолкнет append_float
        mov rbx, DIGITS
        call append_float
        mov rsi, sep
        call copy_str
        fld [prod] ; st0 = произведение, достигшее точности
        call append_float ; rbx = DIGITS не изменился
        mov rsi, sep
        call copy_str
        mov rax, r14
        call append_num ; количество множителей
        mov byte [rdi], 0xa ; завершаем строку переводом строки
        inc rdi
        mov rsi, line
        call write_buf ; выводим строку от rsi до rdi

        inc r13
        cmp r13, EPS_COUNT
        jbe .eps_loop

        call new_line ; пустая строка между блоками разных x
        inc r12
        cmp r12, XS_COUNT
        jb .x_loop
        call exit

; Функция вычисления cos(x) через бесконечное произведение с заданной точностью
; Вход: [x] - аргумент, [eps] - точность (double)
; Выход: rax - количество множителей, [prod] - произведение, [cosx] - cos(x) по команде FCOS
; Множители берутся по одному, пока |произведение - cos(x)| >= eps
cos_prod:
    push rbx
    fld [x] ; st0 = x
    fcos ; st0 = c = cos(x) - эталон для оценки погрешности
    fld [x] ; st0 = x, st1 = c
    fadd st0, st0 ; st0 = 2x
    fldpi ; st0 = pi, st1 = 2x, st2 = c
    fdivp st1, st0 ; st1 = st1 / st0 и выталкивание pi: st0 = 2x/pi, st1 = c
    fmul st0, st0 ; st0 = a = 4x^2/pi^2, st1 = c
    fld1 ; st0 = P = 1 - пустое произведение, st1 = a, st2 = c
    mov [odd], -1 ; 2k-1 при k = 0
    xor rax, rax ; rax = k - количество взятых множителей
    .next:
        inc rax
        add [odd], 2 ; 2k-1 для очередного множителя
        fld1 ; st0 = 1, st1 = P, st2 = a, st3 = c
        fld st2 ; st0 = a, st1 = 1, st2 = P, st3 = a, st4 = c
        fidiv [odd] ; st0 = a/(2k-1), остальные регистры не меняются
        fidiv [odd] ; st0 = a/(2k-1)^2 - делим дважды: квадрат не поместился бы в 32-битное целое для FIDIV
        fsubp st1, st0 ; st0 = 1 - a/(2k-1)^2 - k-й множитель, st1 = P
        fmulp st1, st0 ; st0 = P - новое произведение, st1 = a, st2 = c
        fld st0 ; копия P: st0 = P, st1 = P, st2 = a, st3 = c
        fsub st0, st3 ; st0 = P - cos(x), st1 = P, st2 = a, st3 = c
        fabs ; st0 = |P - cos(x)| - погрешность
        fstp [diff] ; выгружаем погрешность и выталкиваем: st0 = P, st1 = a, st2 = c
        mov rbx, [diff] ; биты double: знак 0, затем порядок и мантисса,
        cmp rbx, [eps] ; поэтому неотрицательные double сравниваются как беззнаковые целые
        jae .next ; точность не достигнута - берём следующий множитель
    fstp [prod] ; произведение с нужной точностью, st0 = a, st1 = c
    fstp st0 ; выталкиваем a: st0 = c
    fstp [cosx] ; выталкиваем c - стек FPU снова пуст
    pop rbx
    ret

; Функция дописывания вещественного числа в виде [-]целая.дробная (без завершающего нуля)
; Вход: st0 - число (выталкивается из стека FPU), rbx - 10^d, где d - знаков после точки, rdi - куда писать
; Выход: rdi указывает на байт после последней цифры
; Перед положительным числом ставится пробел, чтобы столбцы таблицы не сдвигались
append_float:
    push rax
    push rdx
    push rsi
    mov [tmp], rbx
    fild [tmp] ; st0 = 10^d, st1 = число
    fmulp st1, st0 ; st0 = число * 10^d
    fistp [tmp] ; округляем st0 до ближайшего целого, сохраняем в tmp и выталкиваем
    mov rax, [tmp]
    mov byte [rdi], ' ' ; знак положительного числа
    cmp rax, 0
    jge .abs
    mov byte [rdi], '-'
    neg rax ; дальше работаем с модулем
    .abs:
        inc rdi
        xor rdx, rdx
        div rbx ; rax = целая часть, rdx = дробная в единицах 10^-d
        call append_num ; целая часть
        mov rsi, rdi ; здесь окажется ведущая единица
        mov rax, rdx
        add rax, rbx ; 10^d + дробная: ведущие нули дробной части не теряются
        call append_num ; пишем "1" и d цифр дробной части
        mov byte [rsi], '.' ; ведущую единицу заменяем точкой
    pop rsi
    pop rdx
    pop rax
    ret
