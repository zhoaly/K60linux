/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <string.h>

void *memcpy(void *dest, const void *src, size_t len)
{
	unsigned char *out = dest;
	const unsigned char *in = src;

	for (size_t i = 0; i < len; i++)
		out[i] = in[i];
	return dest;
}

void *memmove(void *dest, const void *src, size_t len)
{
	unsigned char *out = dest;
	const unsigned char *in = src;

	if ((size_t)out < (size_t)in) {
		for (size_t i = 0; i < len; i++)
			out[i] = in[i];
		return dest;
	}
	while (len) {
		len--;
		out[len] = in[len];
	}
	return dest;
}

void *memset(void *dest, int value, size_t len)
{
	unsigned char *out = dest;

	for (size_t i = 0; i < len; i++)
		out[i] = (unsigned char)value;
	return dest;
}

int memcmp(const void *left, const void *right, size_t len)
{
	const unsigned char *a = left;
	const unsigned char *b = right;

	for (size_t i = 0; i < len; i++) {
		if (a[i] != b[i])
			return a[i] - b[i];
	}
	return 0;
}

void *memchr(const void *buffer, int value, size_t len)
{
	const unsigned char *bytes = buffer;

	for (size_t i = 0; i < len; i++) {
		if (bytes[i] == (unsigned char)value)
			return (void *)(bytes + i);
	}
	return NULL;
}

size_t strlen(const char *text)
{
	const char *end = text;

	while (*end)
		end++;
	return (size_t)(end - text);
}

size_t strnlen(const char *text, size_t maxlen)
{
	size_t len = 0;

	while (len < maxlen && text[len])
		len++;
	return len;
}

char *strrchr(const char *text, int value)
{
	const char *last = NULL;

	do {
		if (*text == (char)value)
			last = text;
	} while (*text++);
	return (char *)last;
}
