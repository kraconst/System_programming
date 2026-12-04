build:
	fasm task_1.asm
	ld task_1.o -lc -lncurses -dynamic-linker /lib64/ld-linux-x86-64.so.2 -o task_1
	fasm task_2.asm
	ld task_2.o -o task_2

clean:
	rm -f task_1.o task_2.o
