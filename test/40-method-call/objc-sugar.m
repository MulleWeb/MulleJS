#import <MulleJS/MulleJS.h>

#include <stdio.h>


void  test_objc_call( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "id obj = [NSString stringWithString:@\"VfL Bochum 1848\"]; \n"
    "print( 'hello: ' + obj); \n"
   ];
}

int  main( int argc, char *argv[])
{
   test_objc_call();

   return( 0);
}
