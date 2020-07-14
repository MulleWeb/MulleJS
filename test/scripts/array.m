#import <MulleJS/MulleJS.h>

#include <stdio.h>



@interface Hello : NSObject

+ (void) printArray:(NSArray *) value;

@end


@implementation Hello

+ (void) printArray:(NSArray *) value
{
   printf( "%s %s\n", __PRETTY_FUNCTION__, [value cStringDescription]);
}

@end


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


int  main( int argc, char *argv[])
{
   test_array();
   return( 0);
}
