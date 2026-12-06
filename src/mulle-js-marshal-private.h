//
//  mulle-js-marshal-private.h
//  MulleJS
//
//  Copyright (c) 2026 Nat! - Mulle kybernetiK.
//  All rights reserved.
//
//
//  Redistribution and use in source and binary forms, with or without
//  modification, are permitted provided that the following conditions are met:
//
//  Redistributions of source code must retain the above copyright notice, this
//  list of conditions and the following disclaimer.
//
//  Redistributions in binary form must reproduce the above copyright notice,
//  this list of conditions and the following disclaimer in the documentation
//  and/or other materials provided with the distribution.
//
//  Neither the name of Mulle kybernetiK nor the names of its contributors
//  may be used to endorse or promote products derived from this software
//  without specific prior written permission.
//
//  THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
//  AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
//  IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
//  ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
//  LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
//  CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
//  SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
//  INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
//  CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
//  ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
//  POSSIBILITY OF SUCH DAMAGE.
//

//
//  mulle-js-marshal.h
//  MulleJS - mquickjs port
//
//  The JS-value side of the Objective-C bridge, ported from
//  mulle-js-objective-c.m (mujs) to mquickjs.
//
//  Two things are fundamentally different from the mujs version:
//
//  1. mquickjs has no value stack. mujs pushed results with js_pushnumber()
//     and read arguments by index with js_tonumber(J, i). mquickjs passes
//     arguments as a C array and *returns* a value, so every helper that used
//     to push now returns a JSValue.
//
//  2. JS_ToCString() writes into a 5 byte JSCStringBuf, so a longer string
//     points into the JS string, which the compacting GC moves. Every string
//     that outlives the call must be copied immediately, and no other engine
//     call may happen in between.
//
//  This header is deliberately engine-only: it needs mquickjs.h and the
//  Objective-C runtime, but not MulleJS itself, so it can be compiled and
//  tested on its own (see marshalprobe.c).
//
#ifndef mulle_js_marshal_h__
#define mulle_js_marshal_h__

#include "mquickjs.h"

/*
 * The Objective-C runtime is only needed for `id` and the container
 * conversions. MULLE_JS_MARSHAL_NO_OBJC lets the engine-only part be compiled
 * and tested on its own (marshalprobe.c), which is what makes step 2
 * verifiable before the stdlib question is settled.
 */
#ifndef MULLE_JS_MARSHAL_NO_OBJC
# import <MulleObjC/MulleObjC.h>
# import <MulleObjCValueFoundation/_MulleObjCConcreteNumber.h>
/* the runtime's headers live in their own subdirectory of the include root,
   which is how MulleObjC itself reaches them (MulleObjC/mulle-objc.h includes
   <mulle-objc-runtime/mulle-objc-c-types.h>); a bare <mulle-metaabi.h> would
   need that subdirectory on the include path, and the project's build does not
   put it there */
# include <mulle-objc-runtime/mulle-metaabi.h>
#endif

#include <string.h>
#include <stdlib.h>
#include <math.h>
#include <limits.h> /* UINT_MAX, LONG_MIN/MAX, LLONG_MIN/MAX, ULONG/ULLONG_MAX */

/*
 * The class id that tags "this userdata is an Objective-C object".
 *
 * mquickjs user classes start at JS_CLASS_USER and JS_NewObjectClassUser()
 * requires class_id >= JS_CLASS_USER, so a wrapper class has to be declared in
 * the standard library the context is built with. MulleJS declares these two
 * (see src/mulle_js_stdlib_ids-private.h); against the *stock* mqjs stdlib, which
 * declares none, they are refused rather than read out of bounds.
 *
 * These duplicate mulle_js_stdlib_ids-private.h, which is the source of truth.
 * They have to go: this header predates that one and is still used with the
 * stock library by marshalprobe, which relies on the count being small. See the
 * port notes for how to reconcile them.
 */
#define MULLE_JS_ID_USERDATA_CLASS   JS_CLASS_USER

/* same as the mujs VOIDPTR_TAG, but a distinct class id rather than a string */
#define MULLE_JS_VOIDPTR_USERDATA_CLASS (JS_CLASS_USER + 1)


/*
 * Copy a JS string out of the engine, immediately.
 *
 * JS_ToCString() returns a pointer that is either the 5 byte scratch buffer
 * (`buf`) or a pointer *into* the JS string. The GC is compacting, so the
 * result must be copied before any further engine call. Callers that only need
 * the string for the duration of a C call can use JS_ToCString() directly.
 */
static inline char   *mulle_js_marshal_copy_string( JSContext *ctx,
                                                    JSValue val,
                                                    char *dst,
                                                    size_t dst_len)
{
   JSCStringBuf   buf;
   const char     *s;
   size_t         n;

   s = JS_ToCString( ctx, val, &buf);
   if( ! s)
      return( NULL);

   n = strlen( s);
   if( n >= dst_len)
      n = dst_len - 1;
   memcpy( dst, s, n);
   dst[ n] = 0;
   return( dst);
}


/*
 * Wrap an Objective-C object as a JS userdata.
 *
 * This replaces js_newuserdata(J, ID_TAG, obj, 0). The finalizer is
 * deliberately absent: the engine must never release an Objective-C object.
 */
static inline JSValue   mulle_js_marshal_new_object_userdata( JSContext *ctx,
                                                              id obj)
{
   JSValue   ud;

   ud = JS_NewObjectClassUser( ctx, MULLE_JS_ID_USERDATA_CLASS, 0);
   if( JS_IsException( ud))
      return( ud);

   JS_SetOpaque( ctx, ud, (void *) obj);
   return( ud);
}


static inline JSValue   mulle_js_marshal_new_voidptr_userdata( JSContext *ctx,
                                                               void *p)
{
   JSValue   ud;

   ud = JS_NewObjectClassUser( ctx, MULLE_JS_VOIDPTR_USERDATA_CLASS, 0);
   if( JS_IsException( ud))
      return( ud);

   JS_SetOpaque( ctx, ud, p);
   return( ud);
}


static inline id   mulle_js_marshal_object_from_userdata( JSContext *ctx,
                                                          JSValue val)
{
   if( JS_GetClassID( ctx, val) != MULLE_JS_ID_USERDATA_CLASS)
      return( nil);
   return( (id) JS_GetOpaque( ctx, val));
}


static inline void   *mulle_js_marshal_voidptr_from_userdata( JSContext *ctx,
                                                              JSValue val)
{
   if( JS_GetClassID( ctx, val) != MULLE_JS_VOIDPTR_USERDATA_CLASS)
      return( NULL);
   return( JS_GetOpaque( ctx, val));
}


//
// The numeric coercions mujs had in jsValue.c, kept because the bridge's
// argument marshalling is specified in terms of them (they clamp instead of
// wrapping, which is what the Objective-C side expects).
//
static inline unsigned int   mulle_js_marshal_unsignedint_from_number( double n)
{
   if( n <= 0) return( 0);
   if( isnan( n)) return( 0);
   if( n > (double) UINT_MAX) return( UINT_MAX);
   return( (unsigned int) n);
}


static inline long   mulle_js_marshal_long_from_number( double n)
{
   if( n == 0) return( 0);
   if( isnan( n)) return( 0);
   n = (n < 0) ? -floor( -n) : floor( n);
   if( n < (double) LONG_MIN) return( LONG_MIN);
   if( n > (double) LONG_MAX) return( LONG_MAX);
   return( (long) n);
}


static inline unsigned long   mulle_js_marshal_unsignedlong_from_number( double n)
{
   if( n <= 0) return( 0);
   if( isnan( n)) return( 0);
   if( n > (double) ULONG_MAX) return( ULONG_MAX);
   return( (unsigned long) n);
}


static inline long long   mulle_js_marshal_longlong_from_number( double n)
{
   if( n == 0) return( 0);
   if( isnan( n)) return( 0);
   n = (n < 0) ? -floor( -n) : floor( n);
   if( n < (double) LLONG_MIN) return( LLONG_MIN);
   if( n > (double) LLONG_MAX) return( LLONG_MAX);
   return( (long long) n);
}


static inline unsigned long long   mulle_js_marshal_unsignedlonglong_from_number( double n)
{
   if( n <= 0) return( 0);
   if( isnan( n)) return( 0);
   if( n > (double) ULLONG_MAX) return( ULLONG_MAX);
   return( (unsigned long long) n);
}


#endif /* mulle_js_marshal_h__ */