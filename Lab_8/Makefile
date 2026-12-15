build:
	fasm server.asm
	ld server.o -o server
	fasm client.asm
	ld client.o -o client
	fasm cos.asm
	ld cos.o -o cos

clean:
	rm -f server.o client.o cos.o
