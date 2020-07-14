#import <MulleJS/MulleJS.h>

#include <stdio.h>



@interface Hello : NSObject

+ (void) printDictionary:(NSDictionary *) value;

@end


@implementation Hello

+ (void) printDictionary:(NSDictionary *) value
{
   printf( "%s %s\n", __FUNCTION__, [value cStringDescription]);
}


@end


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


int  main( int argc, char *argv[])
{
   test_dictionary();
   return( 0);
}
