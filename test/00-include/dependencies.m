#import <MulleJS/MulleJS.h>

//
//  The generated test headers, as `mulle-sde howto cat testing` tells you to
//  use them. They enumerate every header of every dependency of MulleJS.
//
//  This test exists so that a stale one is noticed: no test used to include
//  them, so they sat there for months still pulling in <mujs.h> long after
//  mujs had been replaced by mulle-quickjs. Now the suite refuses to compile.
//
#include "include.h"
#include "import.h"

#include <stdio.h>


int  main( int argc, char *argv[])
{
   MulleJS  *js;

   js = [MulleJS object];
   [js runScriptUTF8String:"print( 1 + 1);"];

   return( 0);
}
