TARGET = kedamangavip.dylib

CC = clang -arch arm64
SYSROOT = $(shell xcrun --sdk iphoneos --show-sdk-path)

CFLAGS = -isysroot $(SYSROOT) \
         -target arm64-apple-ios15.0 \
         -Wall -O2 -fPIC -shared \
         -fobjc-arc

LDFLAGS = -framework Foundation -lobjc

SOURCES = hook.m

all: $(TARGET)
	@echo "✅ 编译完成: $(TARGET)"
	@ls -la $(TARGET)

$(TARGET): $(SOURCES)
	$(CC) $(CFLAGS) -o $@ $^ $(LDFLAGS)
	@codesign -f -s - $@ 2>/dev/null || true

clean:
	rm -f $(TARGET) *.o

.PHONY: all clean
