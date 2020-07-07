#import "import-private.h"

#include <stdio.h>

#include "version.h"

#import "MulleJS.h"

typedef struct
{
   float   x;
   float   y;
   int     w;
   int     h;
} Rect;


@interface Hello : NSObject

+ (void) printBool:(BOOL) value;
+ (void) printChar:(char) value;
+ (void) printInt:(int) value;
+ (void) printCString:(char *) value;
+ (void) printRect:(Rect) rect;
+ (void) printInt:(int) a
              int:(int) b;

+ (void) printRect:(Rect) value;
+ (void) printArray:(NSArray *) value;
+ (void) printDictionary:(NSDictionary *) value;

@end


@implementation Hello

+ (void) printBool:(BOOL) value
{
   printf( "%s %s\n", __PRETTY_FUNCTION__, value ? "YES" : "NO");
}


+ (void) printChar:(char) value
{
   printf( "%s '%c'\n", __PRETTY_FUNCTION__, value);
}


+ (void) printUnsignedChar:(unsigned char) value
{
   printf( "%s '%c'\n", __PRETTY_FUNCTION__, value);
}


+ (void) printShort:(short) value
{
   printf( "%s %d\n", __PRETTY_FUNCTION__, value);
}


+ (void) printUnsignedShort:(unsigned short) value
{
   printf( "%s %d\n", __PRETTY_FUNCTION__, value);
}


+ (void) printInt:(int) value
{
   printf( "%s %d\n", __PRETTY_FUNCTION__, value);
}

+ (void) printUnsignedInt:(int) value
{
   printf( "%s %d\n", __PRETTY_FUNCTION__, value);
}

+ (void) printLong:(int) value
{
   printf( "%s %d\n", __PRETTY_FUNCTION__, value);
}

+ (void) printUnsignedLong:(int) value
{
   printf( "%s %d\n", __PRETTY_FUNCTION__, value);
}


+ (void) printCString:(char *) value
{
   printf( "%s %s\n", __PRETTY_FUNCTION__, value);
}


+ (void) printInt:(int) a
              int:(int) b
{
   printf( "%s %d,%d\n", __PRETTY_FUNCTION__, a, b);
}


+ (void) printRect:(Rect) value
{
   printf( "%s %.f,%.f,%d,%d\n", __PRETTY_FUNCTION__, value.x, value.y, value.w, value.h);
}


+ (void) printArray:(NSArray *) value
{
   printf( "%s %s\n", __PRETTY_FUNCTION__, [value cStringDescription]);
}


+ (void) printDictionary:(NSDictionary *) value
{
   printf( "%s %s\n", __PRETTY_FUNCTION__, [value cStringDescription]);
}

+ (Rect) rect
{
   Rect   value;

   value.x = 18;
   value.y = 48;
   value.w = 1848;
   value.h = -1848;

   return( value);
}

+ (Rect) plus1Rect:(Rect) a
{
   a.x += 1;
   a.y += 1;
   a.w += 1;
   a.h += 1;
   return( a);
}


@end



void  test_rect_reverse( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var cls=objc_getClass('Hello'); \n"
    "var sel=objc_registerSelector('rect'); \n"
    "var rect=objc_call( cls, sel, null); \n"
    "print( 'Rect:' + rect.toString()); \n"
   ];
}


void  test_rect( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var cls=objc_getClass('Hello'); \n"
    "var sel=objc_registerSelector('printRect:'); \n"
    "objc_call( cls, sel, [ 18.0, 48.0, 1848, -1 ]); \n"
   ];
}


void  test_array( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var cls=objc_getClass('Hello'); \n"
    "var sel=objc_registerSelector('printArray:'); \n"
    "objc_call( cls, sel, [ 18.0, 48.0, 'VfL Bochum', true ]); \n"
   ];
}


void  test_dictionary( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var cls=objc_getClass('Hello'); \n"
    "var sel=objc_registerSelector('printDictionary:'); \n"
    "objc_call( cls, sel, { 'a': 18.0, 'b': 48.0, 'c':'VfL Bochum', 'd': true }) \n"
   ];
}


void  test_twoparam( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var cls=objc_getClass('Hello'); \n"
    "var sel=objc_registerSelector('printInt:int:'); \n"
    "objc_call( cls, sel, 18, 48); \n"
   ];
}



void  test_twoparam_objc( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "objc( 'Hello', 'printInt:', 18, 'int:', 48); \n"
   ];
}



/*
 * This doesn't work anymore because the NSNumber object
 * will be auto-converted to a `double` in JavaScript
 */
void  test_float( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var cls=objc_getClass('NSNumber'); \n"
    "var sel=objc_registerSelector('numberWithFloat:'); \n"
    "var obj=objc_call( cls, sel, -18.48e18); \n"
    "var sel2=objc_registerSelector('floatValue'); \n"
    "var value=objc_call( obj, sel2); \n"
    "print( 'value: ' + value.toString()); \n"
   ];
}


void  test_double( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var cls=objc_getClass('NSNumber'); \n"
    "var sel=objc_registerSelector('numberWithDouble:'); \n"
    "var obj=objc_call( cls, sel, -18.48e184); \n"
    "var sel2=objc_registerSelector('doubleValue'); \n"
    "var value=objc_call( obj, sel2); \n"
    "print( 'value: ' + value.toString()); \n"
   ];
}

void  test_hello( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var i = 0; \n"
    "for( i = 0; i < 10000; i++) \n"
    "{ \n"
    "var cls=objc_getClass('Hello'); \n"
    "var sel=objc_registerSelector('rectForRect:'); \n"
    "objc_call( cls, sel, [ 18.0, 48.0, 1848, -1 ]); \n"
    "}\n"
    ];

}

/*
   void test_loop(void)
   rect.x = 1000000

   real   0m2.642s
   user   0m2.608s
   sys   0m0.027s
*/
void  test_loop( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var i = 0; \n"
    "var rect = [ 0, 1848.0, 1848, -1 ]; \n"
    "for( i = 0; i < 1000000; i++) \n"
    "{ \n"
    "   var cls=objc_getClass('Hello'); \n"
    "   var sel=objc_registerSelector('plus1Rect:'); \n"
    "   rect = objc_call( cls, sel, rect); \n"
    "}\n"
    "print( 'rect.x = ' + rect[ 0].toString()); \n"
   ];
}


void  test_objc_call( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptCString:""
    "var obj = [NSString stringWithString:'VfL Bochum 1848']; \n"
    "print( 'hello: ' + obj); \n"
   ];
}

int  main( int argc, char *argv[])
{
   test_objc_call();

/*
   test_twoparam_objc();
   test_float();
   test_double();
   test_rect_reverse();
   test_dictionary();
   test_array();
   test_rect();
   test_twoparam();
   test_hello();
   test_loop();
*/
   return( 0);
}
