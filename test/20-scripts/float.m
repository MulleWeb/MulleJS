#import <MulleJS/MulleJS.h>

#include <stdio.h>


/*
 * This doesn't work anymore because the NSNumber object
 * will be auto-converted to a `double` in JavaScript
 */
void  test_float( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   [js runScriptUTF8String:""
    "var cls=objc_getClass('NSNumber'); \n"
    "var sel=objc_registerSelector('numberWithFloat:'); \n"
    "var obj=objc_call( cls, sel, -18.48e18); \n"
    "var sel2=objc_registerSelector('floatValue'); \n"
    "var value=objc_call( obj, sel2); \n"
    "print( 'value: ' + value.toString()); \n"
   ];
}


int  main( int argc, char *argv[])
{
   test_float();
   return( 0);
}
