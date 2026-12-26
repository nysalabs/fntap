// fntap-fnusage: единственный вызов системной настройки Globe-клавиши
// тем же путём, что и System Settings. Агент FnTap этот файл не использует:
// он только читает значение. Здесь намеренно нет других системных вызовов
// сверх одного SPI-функции Carbon и чтения преференсов для проверки.
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Экспортируется Carbon/HIToolbox; в публичных заголовках объявления нет.
// Возвращаемое значение не гарантируется — результат проверяем чтением ниже.
extern long TISUpdateFnUsageType(long fnUsageType);

static const char *usage(void) {
  return "usage: fntap-fnusage set <0|1|2|3>\n";
}

static void print_usage(FILE *out) {
  fputs(usage(), out);
}

int main(int argc, const char *argv[]) {
  if (argc == 2 && (strcmp(argv[1], "--help") == 0 || strcmp(argv[1], "-h") == 0)) {
    print_usage(stdout);
    return 0;
  }
  if (argc != 3 || strcmp(argv[1], "set") != 0) {
    fprintf(stderr, "fntap-fnusage: expected 'set <0|1|2|3>'\n");
    print_usage(stderr);
    return 2;
  }

  char *end = NULL;
  long wanted = strtol(argv[2], &end, 10);
  if (end == argv[2] || *end != '\0' || wanted < 0 || wanted > 3) {
    fprintf(stderr, "fntap-fnusage: значение должно быть целым 0..3, получено '%s'\n", argv[2]);
    print_usage(stderr);
    return 2;
  }

  TISUpdateFnUsageType(wanted);

  CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("AppleFnUsageType"),
                                                    CFSTR("com.apple.HIToolbox"));
  if (raw == NULL) {
    fprintf(stderr, "fntap-fnusage: AppleFnUsageType не задан после установки %ld\n", wanted);
    return 1;
  }
  long long actual = -1;
  if (CFGetTypeID(raw) == CFNumberGetTypeID()) {
    CFNumberGetValue((CFNumberRef)raw, kCFNumberLongLongType, &actual);
  }
  CFRelease(raw);
  if (actual != wanted) {
    fprintf(stderr, "fntap-fnusage: AppleFnUsageType=%lld после установки, ожидалось %ld\n",
            actual, wanted);
    return 1;
  }
  return 0;
}
