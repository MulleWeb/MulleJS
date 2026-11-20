//
// TEST: a local declaration written with a type name
//
// B2 of research/mjsbench/INTERPRETED-OBJC-PLAN.md. A typed declaration is the
// one place where Objective-C source is not JavaScript:
//
//   Foo *bar;    a declaration, when Foo names a type
//   a * b;       a multiplication, when a does not
//
// Those are the same three tokens, so the engine cannot tell them apart and does
// not pretend to: it asks the host (JS_SetObjCTypeNameFunc) and the bridge
// answers with the C and Foundation words a method body is written with, plus
// every class the runtime has -- a class name is a type name in Objective-C the
// same way it is a receiver, and a class that appears later is found like any
// other. The question is asked in *text*, so `unsigned int` is two names and
// both are answered, and it is asked only where a declaration can start, so a
// script that declares nothing pays nothing for the hook.
//
// The type is parsed, not obeyed: a declared name is an ordinary JavaScript
// variable, because what a value is keeps being decided by the value. So this
// test checks that the declarations parse and that the variables are the ones
// that were assigned -- not that `int` truncates or that `NSString *` unwraps.
// What the parsed types are for is the checking of B4 (there is nothing to check
// against yet).
//
// Both places a declaration can start are covered: a statement, and the
// initialiser of a for loop -- in a method body and at the top level of a
// script, which is the same statement parser.
//
// A declaration does not initialise: a declared name that was never assigned is
// `undefined`, the same nothing a plain JavaScript variable is, and not nil.
// `Greeter *g = nil` is the one that is nil, and the last line below is the two
// of them side by side, because the difference is easy to assume away.
//
// The negative is the interesting half. A name the host does not call a type is
// not a type, so `NotAType x;` stays the syntax error it is in JavaScript --
// loud, and the fix is to write `id` -- rather than quietly becoming a variable
// of some unknown type. A struct name is a type name like any other, for the
// same reason a class name is one: `NSRange r;` declares. (What a declared
// NSRange holds is test/65-nsrange's business.)
//
#import <MulleJS/MulleJS.h>

#include <stdio.h>


@interface Greeter : NSObject

@end


// Implemented in JavaScript at runtime (the script in main()), declared here so
// that the calls below are compiled calls to these selectors.
@interface Greeter( JavaScript)

- (int) typedSum;         // the primitive types, a qualifier, two declarators
- (id) typedPointer;       // a class name as a type name, and self
- (int) typedLoop;         // a typed for initialiser

@end


@implementation Greeter

@end


static char   script[] =
   "objc_add_method( 'Greeter', 'typedSum', 'i@:', function()\n"
   "{\n"
   "   int            i = 3;\n"
   "   int            j;\n"
   "   unsigned int   u = 7;\n"
   "   BOOL           flag = YES;\n"
   "   int            a = 1, b = 2;\n"
   "   const char     *c;\n"
   "\n"
   "   j  = i + 4;\n"
   "   c  = nil;\n"
   "   return( i + j + u + a + b + (flag ? 1 : 0) + (c == nil));\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'typedPointer', '@@:', function()\n"
   "{\n"
   "   NSString   *s = @\"Hello\";\n"
   "   Greeter    *g = self;\n"
   "\n"
   "   return( s.length + '/' + (g === self));\n"
   "});\n"
   "\n"
   "objc_add_method( 'Greeter', 'typedLoop', 'i@:', function()\n"
   "{\n"
   "   int   total = 0;\n"
   "   int   step;\n"
   "\n"
   "   step = 1;\n"
   "   for( int i = 1; i < 5; i = i + step)\n"
   "      total = total + i;\n"
   "\n"
   "   return( total);\n"
   "});\n"
   "\n"
   "/* the same at the top level of a script: a type that is two words, a scalar,\n"
   "   a class name, and a class pointer with and without an initialiser */\n"
   "int          four = 4;\n"
   "double       half = 0.5;\n"
   "unsigned     long big = 1848;\n"
   "NSString     *name = @\"Bochum\";\n"
   "Greeter      *greeter;\n"
   "Greeter      *nothing = nil;\n"
   "\n"
   "print( 'top: ' + (four + half) + ' ' + name + ' ' + big + ' '\n"
   "       + (greeter === nil) + ' ' + (greeter === undefined) + ' '\n"
   "       + (nothing === nil));\n";


static int   failures;


static void   expect( int value, int expected, char *what)
{
   if( value != expected)
   {
      mulle_printf( "FAIL %s: expected %d, got %d\n", what, expected, value);
      ++failures;
      return;
   }
   mulle_printf( "ok   %s (%d)\n", what, value);
}


static void   expectString( NSString *s, char *expected, char *what)
{
   char   *c;

   c = s ? [s UTF8String] : NULL;
   if( ! c || strcmp( c, expected))
   {
      mulle_printf( "FAIL %s: expected \"%s\", got \"%s\"\n", what, expected,
                    c ? c : "(nil)");
      ++failures;
      return;
   }
   mulle_printf( "ok   %s (%s)\n", what, c);
}


// The two halves of the collision. A script that runs proves which way the
// tokens were read: `Greeter *g;` runs only if it was taken as a declaration,
// because as an expression it would be a read of a class name, which is not a
// variable. `a * b;` runs only if it was taken as an expression, because there
// is no type named a.
static void   expectRuns( MulleJS *js, char *source, char *what)
{
   if( ! [js runScriptUTF8String:source])
   {
      mulle_printf( "FAIL %s: it did not run\n", what);
      ++failures;
      return;
   }
   mulle_printf( "ok   %s\n", what);
}


static void   expectRefused( MulleJS *js, char *source, char *what)
{
   if( [js runScriptUTF8String:source])
   {
      mulle_printf( "FAIL %s: it ran\n", what);
      ++failures;
      return;
   }
   mulle_printf( "ok   %s\n", what);
}


int   main( int argc, char *argv[])
{
   Greeter   *greeter;
   MulleJS   *js;

   js = [MulleJS object];
   if( ! [js runScriptUTF8String:script])
   {
      mulle_printf( "FAIL the script did not run\n");
      return( 1);
   }

   greeter = [Greeter object];

   expect( [greeter typedSum], 22, "typed declarations in a method body");
   expectString( [greeter typedPointer], "5/true",
                 "a class name is a type name, and self is the receiver");
   expect( [greeter typedLoop], 10, "a typed for initialiser");

   // the collision, both ways round
   expectRuns( js, "Greeter *g;",
               "a type name at the start of a statement declares");
   expectRuns( js, "var a = 6;\nvar b = 7;\na * b;",
               "a name that is not a type name is still an expression");

   // and what is not a type name is not one. A struct name is a type name: a
   // value of one is carried as a JavaScript array, like any struct
   expectRuns( js, "NSRange r;", "a struct name is a type name");
   expectRefused( js, "NotAType x;", "an unknown type name is refused");

   return( failures ? 1 : 0);
}
