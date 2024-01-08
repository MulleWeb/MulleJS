# MulleJS

#### 🔰 MulleJS is a JavaScript interpreter for Objective-C

This is experimental.



| Release Version                                       | Release Notes
|-------------------------------------------------------|--------------
| ![Mulle kybernetiK tag](https://img.shields.io/github/tag/MulleWeb/MulleJS.svg?branch=release) [![Build Status](https://github.com/MulleWeb/MulleJS/workflows/CI/badge.svg?branch=release)](//github.com/MulleWeb/MulleJS/actions) | [RELEASENOTES](RELEASENOTES.md) |








### You are here

![Overview](overview.dot.svg)


## Add

Use [mulle-sde](//github.com/mulle-sde) to add MulleJS to your project:

``` sh
mulle-sde add github:MulleWeb/MulleJS
```

## Install

### Install with mulle-sde

Use [mulle-sde](//github.com/mulle-sde) to build and install MulleJS and all dependencies:

``` sh
mulle-sde install --prefix /usr/local \
   https://github.com//MulleJS/archive/latest.tar.gz
```

### Manual Installation

Install the requirements:

| Requirements                                 | Description
|----------------------------------------------|-----------------------
| [mujs](https://github.com/mulle-nat/mujs)             | 
| [MulleFoundationBase](https://github.com/MulleFoundation/MulleFoundationBase)             | 🧱 MulleFoundationBase amalgamates Foundations projects
| [mulle-objc-list](https://github.com/mulle-objc/mulle-objc-list)             | 📒 Lists mulle-objc runtime information contained in executables.

Download the latest [tar](https://github.com/MulleWeb/MulleJS/archive/refs/tags/latest.tar.gz) or [zip](https://github.com/MulleWeb/MulleJS/archive/refs/tags/latest.zip) archive and unpack it.

Install **MulleJS** into `/usr/local` with [cmake](https://cmake.org):

``` sh
cmake -B build \
      -DCMAKE_INSTALL_PREFIX=/usr/local \
      -DCMAKE_PREFIX_PATH=/usr/local \
      -DCMAKE_BUILD_TYPE=Release &&
cmake --build build --config Release &&
cmake --install build --config Release
```

### Platforms and Compilers

All platforms and compilers supported by
[mulle-c11](//github.com/mulle-c/mulle-c11).


## Author

[Nat!](https://mulle-kybernetik.com/weblog) for Mulle kybernetiK  

