#import <MulleJS/MulleJS.h>

#include <stdio.h>



int  main( int argc, char *argv[])
{
   MulleJS  *js;

   js = [MulleJS object];
   [js runScriptUTF8String:"print( 'VfL Bochum 1848');"];

   return( 0);
}
