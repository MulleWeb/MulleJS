#import <MulleJS/MulleJS.h>

#include <stdio.h>


/*
 * A class is resolved by name at the send, not by having been installed as a
 * global. `[Dynamic report]` names a class the bridge knows nothing about until
 * the receiver is evaluated, which is what Objective-C does: the name is the
 * lookup.
 */
@interface Dynamic : NSObject

+ (NSString *) report;

@end


@implementation Dynamic

+ (NSString *) report
{
   return( @"a class, resolved by name");
}

@end



void  test_dynamic_class( void)
{
   MulleJS  *js;

   fprintf( stderr, "%s\n", __PRETTY_FUNCTION__);

   js = [MulleJS object];

   /* no global, and still a receiver */
   [js runScriptUTF8String:""
    "print( 'typeof: ' + typeof Dynamic); \n"
    "print( 'send: ' + [Dynamic report]); \n"
   ];

   /* but JavaScript keeps its own namespace: a variable of that name wins */
   [js runScriptUTF8String:""
    "var Dynamic = 'a JavaScript value'; \n"
    "print( 'var: ' + Dynamic); \n"
    "print( 'send to var: ' + [Dynamic report]); \n"
   ];
}


int  main( int argc, char *argv[])
{
   test_dynamic_class();

   return( 0);
}
