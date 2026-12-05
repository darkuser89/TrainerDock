// SPDX-License-Identifier: GPL-3.0-only
// Exercise the actual product identity verifier on the unchanged original.
#import "../../Core/GameIdentity.h"
int main(int argc,const char *argv[]){@autoreleasepool{
    if(argc!=4)return 2;
    NSError *error=nil;NSDictionary *configuration=MTLoadConfiguration(@(argv[2]),&error);
    NSDictionary *profile=MTFindProfile(configuration,@(argv[3]));
    NSDictionary *game=profile ? MTInspectGame(@(argv[1]),profile,&error) : nil;
    if(!game){fprintf(stderr,"Native Originalprüfung fehlgeschlagen: %s\n",(error.localizedDescription ?: @"Profil fehlt.").UTF8String);return 1;}
    if(![game[@"uuid"] isEqual:@"3F56FBEA-0177-3DA9-B2B8-9EF775C297BC"]
       || ![game[@"integrityMode"] isEqual:@"sha256-original"]){fputs("Native Originalidentität stimmt nicht überein.\n",stderr);return 1;}
    NSMutableDictionary *invalid=[profile mutableCopy];invalid[@"enabled"]=@NO;
    if(MTInspectGame(@(argv[1]),invalid,NULL)){fputs("Gesperrtes Profil wurde akzeptiert.\n",stderr);return 1;}
    invalid=[profile mutableCopy];invalid[@"uuids"]=@[@"00000000-0000-0000-0000-000000000000"];
    if(MTInspectGame(@(argv[1]),invalid,NULL)){fputs("Fremde UUID wurde akzeptiert.\n",stderr);return 1;}
    invalid=[profile mutableCopy];invalid[@"bundleIdentifier"]=@"com.nacon.robocoproguecitysteam";
    if(MTInspectGame(@(argv[1]),invalid,NULL)){fputs("Anderes RoboCop-Spiel wurde akzeptiert.\n",stderr);return 1;}
    puts("PASS: native Produkt-Originalprüfung mit vollständiger genehmigter SHA-256-Bindung; gesperrtes Profil, fremde UUID und anderes Spiel bleiben abgewiesen. Kein Spiel gestartet.");
    return 0;
}}
