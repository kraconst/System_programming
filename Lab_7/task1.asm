format elf64
public _start

include 'func.asm' ; библиотека функций

section '.data' writable
    prompt db "Введите команду (exit - выход): ", 0 ; приглашение к вводу
    msg_fork_err db "Ошибка: не удалось создать процесс (fork)", 0xa, 0 ; fork вернул отрицательное значение
    msg_exec_err db "Ошибка: не удалось запустить программу ", 0 ; execve вернул управление - файл не найден или не исполняемый
    msg_done db "Дочерний процесс завершён, код возврата: ", 0 ; сообщение после wait4
    cmd_exit db "exit", 0 ; встроенная команда выхода из оболочки
    dir_lab5 db "../Lab_5/", 0 ; каталог с исполняемыми файлами 5-й лабы
    dir_lab6 db "../Lab_6/", 0 ; каталог с исполняемым файлом 6-й лабы
    dirs dq dir_lab5, dir_lab6, 0 ; список каталогов для поиска короткого имени, 0 - конец списка

section '.bss' writable
    envp rq 1 ; адрес массива переменных окружения родителя
    buffer rb 256 ; строка, введённая пользователем
    argv rq 32 ; массив указателей на аргументы для execve (не более 31 + NULL)
    path rb 512 ; полный путь "каталог + имя" при поиске программы
    numbuf rb 32 ; буфер для перевода числа в строку (number_str)
    status rd 1 ; сюда wait4 запишет статус завершения дочернего процесса

section '.text' executable
    _start:
        mov rax, [rsp] ; rax = argc - на вершине стека лежит число аргументов
        mov rbx, 8 ; envp идёт после argc (8 байт), argv[0..argc-1] и нулевого указателя (8 байт): rsp + argc*8 + 16
        mul rbx ; rax = argc * 8 - размер массива argv в байтах (mul портит rdx, но он здесь ещё не используется)
        add rax, rsp ; прибавляем адрес вершины стека
        add rax, 16 ; пропускаем сам argc и нулевой указатель, завершающий argv
        mov [envp], rax ; сохраняем окружение, чтобы передать его запускаемым программам (ncurses нужен TERM)

    .main_loop:
        mov rsi, prompt ; адрес строки приглашения
        call print_str ; выводим приглашение

        mov rsi, buffer ; читаем строку одним read (до 255 символов), '\n' заменяется нулём
        call input_keyboard ; rax = длина строки или -1
        cmp rax, 0 ; -1 - конец ввода (Ctrl+D) или ошибка чтения
        jl .quit ; завершаем оболочку, иначе зациклимся на пустом вводе

        ; разбиваем строку на слова: каждый пробел/таб/перевод строки заменяем нулём, а адреса начала слов кладём в argv
        xor r12, r12 ; r12 = количество найденных слов (argc для новой программы)
        mov rsi, buffer ; rsi бежит по строке

    .skip_spaces:
        mov al, [rsi] ; текущий символ
        cmp al, 0 ; конец строки
        je .parsed
        cmp al, ' ' ; пробел - разделитель
        je .next_char
        cmp al, 9 ; табуляция - разделитель
        je .next_char
        cmp al, 0xa ; перевод строки (Enter) тоже разделитель
        je .next_char
        cmp r12, 31 ; argv рассчитан на 31 аргумент + завершающий NULL
        jae .parsed ; лишние слова отбрасываем, чтобы не выйти за границу массива
        mov [argv + r12*8], rsi ; начало очередного слова - очередной элемент argv
        inc r12 ; увеличиваем число слов

    .word:
        inc rsi ; идём по символам слова
        mov al, [rsi]
        cmp al, 0 ; строка кончилась внутри слова
        je .parsed
        cmp al, ' ' ; нашли конец слова
        je .end_word
        cmp al, 9
        je .end_word
        cmp al, 0xa
        je .end_word
        jmp .word ; обычный символ - продолжаем слово

    .end_word:
        mov byte [rsi], 0 ; разделитель заменяем нулём - слово становится отдельной C-строкой
    .next_char:
        inc rsi ; переходим к следующему символу
        jmp .skip_spaces

    .parsed:
        mov qword [argv + r12*8], 0 ; массив argv обязан заканчиваться нулевым указателем
        cmp r12, 0 ; пустая строка (просто Enter)
        je .main_loop ; ничего не запускаем, снова ждём команду

        mov rsi, [argv] ; rsi = имя команды
        mov rdi, cmd_exit ; rdi = "exit"
        call str_equal ; сравниваем строки, rax = 1 если равны
        cmp rax, 1
        je .quit ; встроенная команда exit - выходим из оболочки

        mov rax, 57 ; sys_fork - создаём копию текущего процесса
        syscall
        cmp rax, 0 ; в родителе rax = pid ребёнка, в ребёнке rax = 0
        je .child ; ветка дочернего процесса
        jg .parent ; ветка родительского процесса

        mov rsi, msg_fork_err ; rax < 0 - процесс не создан
        call print_str
        jmp .main_loop ; возвращаемся к ожиданию команды

    .parent:
        mov rdi, rax ; ждём именно этого ребёнка (pid из fork)
        mov rsi, status ; адрес, куда ядро запишет статус завершения
        xor rdx, rdx ; options = 0 - блокирующее ожидание завершения
        xor r10, r10 ; rusage = NULL - статистика ресурсов не нужна (4-й аргумент syscall идёт в r10, а не в rcx)
        mov rax, 61 ; sys_wait4: ждём, иначе ребёнок станет зомби, а его вывод и ввод (ncurses) смешаются с приглашением
        syscall
        cmp rax, 0 ; ошибка ожидания - просто ждём следующую команду
        jl .main_loop

        mov rsi, msg_done ; сообщаем о завершении ребёнка
        call print_str
        xor rax, rax ; обнуляем весь rax, т.к. дальше заполним только младший байт
        mov al, byte [status + 1] ; код возврата (exit code) - второй байт статуса (WEXITSTATUS), в памяти little-endian он лежит по адресу status + 1
        mov rsi, numbuf ; буфер для цифр
        call number_str ; код возврата -> строка
        call print_str ; печатаем её
        call new_line
        jmp .main_loop ; родитель снова переходит в режим ожидания команды

    .child:
        mov rdi, [argv] ; первая попытка - запустить имя как есть (путь относительно текущего каталога или абсолютный)
        mov rsi, argv ; argv для новой программы, argv[0] - её имя
        mov rdx, [envp] ; передаём окружение родителя, иначе ncurses в 6-й лабе не узнает тип терминала
        mov rax, 59 ; sys_execve - при успехе образ процесса заменяется и сюда управление уже не вернётся
        syscall

        mov rsi, [argv] ; execve вернулся - значит не получилось; проверяем, есть ли в имени '/'
    .find_slash:
        mov al, [rsi]
        cmp al, 0 ; дошли до конца - слеша нет, это короткое имя
        je .search
        cmp al, '/' ; в имени указан путь - искать по каталогам не нужно
        je .exec_failed
        inc rsi
        jmp .find_slash

    .search:
        xor r13, r13 ; r13 = индекс каталога в списке dirs
    .search_loop:
        mov rsi, [dirs + r13*8] ; адрес строки с каталогом
        cmp rsi, 0 ; список кончился - программа нигде не найдена
        je .exec_failed
        mov rdi, path ; собираем строку path = каталог + имя
        call copy_str ; копируем каталог, rdi указывает на завершающий ноль
        mov rsi, [argv] ; дописываем имя программы
        call copy_str

        mov rdi, path ; пробуем запустить "../Lab_X/имя"
        mov rsi, argv ; argv[0] оставляем коротким именем - программе это не мешает
        mov rdx, [envp]
        mov rax, 59 ; sys_execve
        syscall
        inc r13 ; не вышло - следующий каталог
        jmp .search_loop

    .exec_failed:
        mov rsi, msg_exec_err ; сообщаем об ошибке запуска
        call print_str
        mov rsi, [argv] ; и печатаем введённое имя
        call print_str
        call new_line
        mov rax, 60 ; sys_exit - ребёнок ОБЯЗАН завершиться, иначе он продолжит цикл и появятся две оболочки
        mov rdi, 1 ; код возврата 1 - признак ошибки, его увидит родитель через wait4
        syscall

    .quit:
        call exit ; завершение оболочки с кодом 0
