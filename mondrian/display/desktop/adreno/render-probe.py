#!/usr/bin/env python3
"""Render and read back GLES frames on an MSM DRM render node."""

import ctypes as c
import os
from pathlib import Path
import re
import stat
import sys


P, I, U, F, B, S = c.c_void_p, c.c_int, c.c_uint, c.c_float, c.c_ubyte, c.c_char_p
WIDTH = HEIGHT = 16


def bind(library, name, result, *arguments):
    function = getattr(library, name)
    function.restype = result
    function.argtypes = arguments
    return function


def test_frames():
    gl = c.CDLL("libGLESv2.so.2")
    gl_string = bind(gl, "glGetString", S, U)
    renderer = gl_string(0x1F01).decode()
    print(f"GL_VENDOR={gl_string(0x1F00).decode()}", flush=True)
    print(f"GL_RENDERER={renderer}", flush=True)
    print(f"GL_VERSION={gl_string(0x1F02).decode()}", flush=True)
    if not re.search(r"\b(?:FD7\d\d|Adreno)\b", renderer, re.I):
        raise RuntimeError("The context did not select Adreno hardware")

    create_shader = bind(gl, "glCreateShader", U, U)
    set_source = bind(gl, "glShaderSource", None, U, I, c.POINTER(S), c.POINTER(I))
    compile_shader = bind(gl, "glCompileShader", None, U)
    shader_status = bind(gl, "glGetShaderiv", None, U, U, c.POINTER(I))
    shader_log = bind(gl, "glGetShaderInfoLog", None, U, I, c.POINTER(I), P)
    attach = bind(gl, "glAttachShader", None, U, U)
    program = bind(gl, "glCreateProgram", U)()
    for kind, source in (
        (0x8B31, b"attribute vec2 position; void main() { gl_Position=vec4(position,0.0,1.0); }"),
        (0x8B30, b"precision mediump float; uniform vec4 paint; void main() { gl_FragColor=paint; }"),
    ):
        shader = create_shader(kind)
        set_source(shader, 1, c.byref(S(source)), None)
        compile_shader(shader)
        status = I()
        shader_status(shader, 0x8B81, c.byref(status))
        if not status.value:
            message = c.create_string_buffer(2048)
            shader_log(shader, len(message), None, message)
            raise RuntimeError(message.value.decode(errors="replace"))
        attach(program, shader)
    bind(gl, "glBindAttribLocation", None, U, U, S)(program, 0, b"position")
    bind(gl, "glLinkProgram", None, U)(program)
    status = I()
    bind(gl, "glGetProgramiv", None, U, U, c.POINTER(I))(program, 0x8B82, c.byref(status))
    if not status.value:
        raise RuntimeError("Shader link failed")
    bind(gl, "glUseProgram", None, U)(program)
    paint = bind(gl, "glGetUniformLocation", I, U, S)(program, b"paint")

    texture, fbo = U(), U()
    bind(gl, "glGenTextures", None, I, c.POINTER(U))(1, c.byref(texture))
    bind(gl, "glBindTexture", None, U, U)(0x0DE1, texture)
    bind(gl, "glTexImage2D", None, U, I, I, I, I, I, U, U, P)(
        0x0DE1, 0, 0x1908, WIDTH, HEIGHT, 0, 0x1908, 0x1401, None,
    )
    bind(gl, "glGenFramebuffers", None, I, c.POINTER(U))(1, c.byref(fbo))
    bind(gl, "glBindFramebuffer", None, U, U)(0x8D40, fbo)
    bind(gl, "glFramebufferTexture2D", None, U, U, U, U, I)(
        0x8D40, 0x8CE0, 0x0DE1, texture, 0,
    )
    if bind(gl, "glCheckFramebufferStatus", U, U)(0x8D40) != 0x8CD5:
        raise RuntimeError("Offscreen framebuffer incomplete")
    bind(gl, "glViewport", None, I, I, I, I)(0, 0, WIDTH, HEIGHT)
    vertices = (F * 6)(-1, -1, 3, -1, -1, 3)
    vertex_buffer = U()
    bind(gl, "glGenBuffers", None, I, c.POINTER(U))(1, c.byref(vertex_buffer))
    bind(gl, "glBindBuffer", None, U, U)(0x8892, vertex_buffer)
    bind(gl, "glBufferData", None, U, c.c_ssize_t, P, U)(
        0x8892, c.sizeof(vertices), vertices, 0x88E4,
    )
    bind(gl, "glVertexAttribPointer", None, U, I, U, B, I, P)(
        0, 2, 0x1406, 0, 0, None,
    )
    bind(gl, "glEnableVertexAttribArray", None, U)(0)
    uniform = bind(gl, "glUniform4f", None, I, F, F, F, F)
    draw = bind(gl, "glDrawArrays", None, U, I, I)
    read = bind(gl, "glReadPixels", None, I, I, I, I, U, U, P)
    gl_error = bind(gl, "glGetError", U)
    target = (B * (WIDTH * HEIGHT * 4))()
    for index, expected in enumerate(((64, 128, 192, 255), (12, 180, 48, 255), (216, 35, 103, 255)), 1):
        uniform(paint, *(value / 255 for value in expected))
        draw(0x0004, 0, 3)
        read(0, 0, WIDTH, HEIGHT, 0x1908, 0x1401, target)
        if error := gl_error():
            raise RuntimeError(f"GL error {error:#x}")
        if max(abs(value - expected[i % 4]) for i, value in enumerate(target)) > 1:
            raise RuntimeError(f"Frame {index}: GPU readback mismatch")
        print(f"GPU_FRAME={index} RGBA={tuple(target[:4])} PIXELS={WIDTH * HEIGHT}", flush=True)


def run(path):
    node = Path(path)
    if not node.name.startswith("renderD") or not stat.S_ISCHR(node.stat().st_mode):
        raise ValueError("Expected a DRM render node")
    driver = (Path("/sys/class/drm") / node.name / "device/driver").resolve(strict=True)
    if driver.name not in ("msm", "adreno"):
        raise RuntimeError(f"Unexpected render node driver: {driver}")
    print(f"DRM_RENDER_NODE={node} DRIVER={driver.name}", flush=True)
    gbm = c.CDLL("libgbm.so.1")
    egl = c.CDLL("libEGL.so.1")
    egl_error = bind(egl, "eglGetError", U)

    def check(result):
        if not result:
            raise RuntimeError(f"EGL initialization failed: {egl_error():#x}")
        return result

    descriptor = os.open(node, os.O_RDWR | os.O_CLOEXEC)
    device = display = context = None
    try:
        device = check(bind(gbm, "gbm_create_device", P, I)(descriptor))
        display = check(bind(egl, "eglGetPlatformDisplay", P, U, P, P)(0x31D7, device, None))
        major, minor = I(), I()
        check(bind(egl, "eglInitialize", U, P, c.POINTER(I), c.POINTER(I))(
            display, c.byref(major), c.byref(minor),
        ))
        print(f"EGL_VERSION={major.value}.{minor.value}", flush=True)
        check(bind(egl, "eglBindAPI", U, U)(0x30A0))
        attributes = (I * 5)(0x3033, 0, 0x3040, 4, 0x3038)
        config, count = P(), I()
        check(bind(egl, "eglChooseConfig", U, P, c.POINTER(I), c.POINTER(P), I, c.POINTER(I))(
            display, attributes, c.byref(config), 1, c.byref(count),
        ))
        check(count.value)
        context = check(bind(egl, "eglCreateContext", P, P, P, P, c.POINTER(I))(
            display, config, None, (I * 3)(0x3098, 2, 0x3038),
        ))
        check(bind(egl, "eglMakeCurrent", U, P, P, P, P)(display, None, None, context))
        test_frames()
        print("ADRENO_RENDER_PASS=1", flush=True)
    finally:
        if context:
            bind(egl, "eglMakeCurrent", U, P, P, P, P)(display, None, None, None)
            bind(egl, "eglDestroyContext", U, P, P)(display, context)
        if display:
            bind(egl, "eglTerminate", U, P)(display)
        if device:
            bind(gbm, "gbm_device_destroy", None, P)(device)
        os.close(descriptor)


if __name__ == "__main__":
    run(sys.argv[1])
