#import <MulleJS/MulleJS.h>

#include <stdio.h>

@interface Foo : NSObject

+ (void) print;

@end


@implementation Foo

+ (void) print
{
   mulle_printf( "VfL Bochum 1848\n");
}

@end


int  main( int argc, char *argv[])
{
   MulleJS  *js;

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:"[Foo print];"])
      return( 1);
   return( 0);
}
