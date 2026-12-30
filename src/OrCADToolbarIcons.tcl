# Embedded anti-aliased toolbar icons. Regenerate with node build_toolbar_icons.cjs.
# Both sizes are rendered separately. Palette is 24-bit BGR on D4D4D4 for the
# native toolbar. PhotoPalette is RGB on F5F8FC with transparent margins for Tk.
# BEGIN VECTOR ASSETS
namespace eval ::QuickToolbarIcons {
    variable Keys {help ncadd ncremove offpage pins allpins title page allpages numbers accumulate fix replace navigate locate similar settings inspect refmap bom}
    variable Palette {
        . D4D4D4 A FFFFFE B 6A4929 C ACA094 D E4791C E 6144DB
        F C85379 G 719700 H DBD3CB I FFEDDC J 937E6A K E19D62
        L 95B141 M DAB290 N 7A5D40 O 9280DC P BBB2AA Q D98AA1
        R CAD8A0 S AEBD84 T D1CECB U 9E8D7D V EAB0C0 W E58B3D
        X C7BBAF Y 81A220 Z F7CFAC a ABA0D7 b 886E54 c 9CB25B
        d BD6D27 e D8BFAA f C8B19B g CD6486 h F2B683 i EFC0CD
        j FEE5EA k CE90A4 l C3BFB8 m A38C77 n E4E3E3 o D8C5B3
        p B6A595 q D0A4B2 r EDEAF9 s EDEFE2 t F5D2DB u 725436
        v CF7592 w F5C49A x B39981 y 6E7314 z E5832E 0 994E51
        1 7B64DE 2 BAC49C 3 FAE3CE 4 EFAB70 5 B3A89E 6 E6954E
        7 9BB54F 8 ACC26C 9 A59789 _ DAE4BC - CFC9C3 + 82654A
        ! DCA77A % E4A0B1 * 89A633 = B16C76 , 7D7F30 / D1B6BF
        : 907962 @ 799C0F ? EBD8C8 ~ BED089 ^ FAD9BC
    }
    variable PhotoPalette {
        . F5F8FC A FFFFFF B 29496A C A9B6C5 D 1D79E4 E DB4461
        F 7953C8 G 009771 H CBD3DB I DCEDFF J 778CA2 K 6DA8ED
        L 41B296 M A5C9F3 N 435F7D O E68B9E P C4CED9 Q A48DDC
        R A0D8CA S 98D3C7 T EBF0F7 U 8D9FB1 V C0B0EA W 3F8DE7
        X AFBBC7 Y 23A585 Z ACCFF7 a EBB6C3 b 59738E c 69C1AD
        d 286FBF e C4DBF6 f 9BB1C8 g 8766CF h 83B7F2 i CDC0F0
        j EAE5FE k B4A1E1 l D4DDE5 m 778DA3 n F7F9FD o B3C5D8
        p 95A5B6 q C6BAE9 r F9EAED s E2EFEE t DCD3F6 u 375574
        v 977BD5 w 9AC4F5 x 829AB4 y 14736E z 2F84E6 0 514E99
        1 E1687F 2 B4DED7 3 CFE3FA 4 70ABEF 5 B3C0CD 6 5198EB
        7 52B89F 8 6FC4AF 9 9BABBC _ BCE4DA - E0E9F2 + 4E6987
        ! 8BBAF0 % B1A0E4 * 38AD91 = 7E74B9 , 328280 / D8D2F0
        : 687F98 @ 109E7A ? C8D8EB ~ 89D0BE ^ BCD9FA
    }
    variable Pixels
    array set Pixels {
        help,16 {
            ................ ....-!WDDW!-.... ...MzzhwwhzzM... ..MD4I^hhZI4DM..
            .-z4IZDDDDwI4z-. .!zIIWW3IWWIIz!. .WhII6wII6WIIhW. .DwIIII3WDwIIwD.
            .DwIIII4DZIIIwD. .WhIIII44IIIIhW. .!zIIII^^IIIIz!. .-z4IIIWWIII4z-.
            ..MD4II^^II4DM.. ...MzzhwwhzzM... ....-!WDDW!-.... ................
        }
        help,24 {
            ........................ .........TeMMeT......... .......M6DDDDDD6M....... .....-6DD6hwwh6DD6-.....
            ....-zD43IIIIII34Dz-.... ...-zDwII346WK^IIwDz-... ...6DwII^zDDDDDwIIwD6... ..MD4IIIWDzhhWDz3II4DM..
            ..6D3IIZDD^II3DDZII3D6.. .TD6IIIwD6III3zDZIII6DT. .eDhIIIIw^II^WDz3IIIhDe. .MDwIIIIIII^zDDwIIIIwDM.
            .MDwIIIIIIIWDz^IIIIIwDM. .eDhIIIIII3DD^IIIIIIhDe. .TD6IIIIIII66IIIIIII6DT. ..6D3IIIIIIIIIIIIII3D6..
            ..MD4IIIII3WW3IIIII4DM.. ...6DwIIII^DD^IIIIwD6... ...-zDwIIIIwwIIIIwDz-... ....-zD43IIIIII34Dz-....
            .....-6DD6hwwh6DD6-..... .......M6DDDDDD6M....... .........TeMMeT......... ........................
        }
        ncadd,16 {
            ................ ..lPPPPPPPPl.... .5BBBBBBBBBB5... .NpAAAAAAAApN...
            .BHh6AwzAAAHB... .BHIzWDwAAAHB... .BHAhDWAAAAHB... .BHZDhz6An2S2...
            .BHZZAIhlYGGGLT. .BHAAAAnYG*sGGc. .BHAAAA2G*8ALY@. .bbHHHHSGsAAA~GT
            .lbBBBB2GGLAGGY. ........LGY~GGS. ........Tc@GYS.. ...........T....
        }
        ncadd,24 {
            ........................ ........................ ....PCCCCCCCCCCCP....... ..PNBBBBBBBBBBBBBNP.....
            ..NupXXXXXXXXXXXpuN..... .PBpAAAAAAAAAAAAApBP.... .CBXAWWjAjWzAAAAAXBC.... .CBXA6DW3WDWAAAAAXBC....
            .CBXAA6DDDWjAAAAAXBC.... .CBXAAIDDD3AAAAAAXBC.... .CBXAjWDDDWjAAAnn-UP.... .CBXA6DWI6DWAnTSccST....
            .CBXA66jAA6WnS@GGGG@S... .CBXAAAAAAAnSGGG77GGGS.. .CBXAAAAAAAT@GGGssGGG@T. .CBXAAAAAAnSGGGGssGGGGS.
            .PBpAAAAAAncG7ssAAss7Gc. ..NupXXXXX-cG7ssAAss7Gc. ..PNBBBBBBUSGGGGssGGGGS. ....PCCCCCPT@GGGssGGG@T.
            ............SGGG77GGGS.. .............S@GGGG@S... ..............TSccST.... ........................
        }
        ncremove,16 {
            ................ ..lPPPPPPPPl.... .5BBBBBBBBBB5... .NpAAAAAAAApN...
            .BHh6AwzAAAHB... .BHIzWDwAAAHB... .BHAhDWAAAAHB... .BHZDhz6Anaaa...
            .BHZZAIhT1EEE1T. .BHAAAAn1EEEEEO. .BHAAAAaE11111E. .bbHHHHaErAAAaET
            .lbBBBBaEEEEEE1. ........1EEEEEa. ........TOEE1a.. ...........T....
        }
        ncremove,24 {
            ........................ ........................ ....PCCCCCCCCCCCP....... ..PNBBBBBBBBBBBBBNP.....
            ..NupXXXXXXXXXXXpuN..... .PBpAAAAAAAAAAAAApBP.... .CBXAWWjAjWzAAAAAXBC.... .CBXA6DW3WDWAAAAAXBC....
            .CBXAA6DDDWjAAAAAXBC.... .CBXAAIDDD3AAAAAAXBC.... .CBXAjWDDDWjAAAnn-UP.... .CBXA6DWI6DWAnTaOOaT....
            .CBXA66jAA6WnaEEEEEEa... .CBXAAAAAAAnaEEEEEEEEa.. .CBXAAAAAAATEEEEEEEEEET. .CBXAAAAAAnaEEEEEEEEEEa.
            .PBpAAAAAAnOEOrrrrrrOEO. ..NupXXXXX-OEOrrrrrrOEO. ..PNBBBBBBUaEEEEEEEEEEa. ....PCCCCCPTEEEEEEEEEET.
            ............aEEEEEEEEa.. .............aEEEEEEa... ..............TaOOaT.... ........................
        }
        offpage,16 {
            ................ .eeeeeeeee...... eDDDDDDDDD!..... eD.......!D!....
            eD........!DDDDe eD.......-zKeee. eDKKKKKKKzK..... -KKKKKKKK!......
            ......UJJJJJJJJ- .....:uJJJJJJJBP .PPP:ul.......BP PBBBBU........BP
            ....9B9.......BP .....9BBBBBBBBBP ......PPPPPPPPP. ................
        }
        offpage,24 {
            ........................ ........................ .eMMMMMMMMMMMMe......... .WDDDDDDDDDDDDDe........
            .zzMMMMMMMMMMMDDe....... .zz...........eDDe...... .zz............eDDzzzzK. .zz............eDDzzzzK.
            .zz...........eDDe...... .zzMMMMMMMMMMMDDe....... .WDDDDDDDDDDDDDe........ .eMMMMMMMMMMMMe.........
            .........lCCCCCCCCCCCCl. ........PuBBBBBBBBBBBBN. .......Puu9CCCCCCCCCCuN. ......PuuP...........NN.
            .JNNNNBuP............NN. .JNNNNBuP............NN. ......PuuP...........NN. .......Puu9CCCCCCCCCCuN.
            ........PuBBBBBBBBBBBBN. .........lCCCCCCCCCCCCl. ........................ ........................
        }
        pins,16 {
            ....--.P.P...... ....JJPB.BP..... ...UBBBBBBN5.... .-CBfooooomNP...
            .UBBIJoIIIoBBP.. ..PBIJoIIIoB.... .UBBIIIIIIH:+P.. .-9BIIII322222..
            .5bBIII3@@YYY@7. .5bB3II2@AAAA_Y. ...NBBb2GYYYY@Y. ....bbl2YsY_sRY.
            ....55.2YAYsA_Y. .......2@_@R_~Y. ........7YYYYYS. ................
        }
        pins,24 {
            ........................ ......l+l.JJ.l+l........ ......CBC.NN.CBC........ .....C+BuNBBNuB+C.......
            ....CBuNNNNNNNNuBC...... ..lC+u3IIIIIIII3u+Cl.... ..+BBNI?m?IIIIIINBB+.... ..lCuNImBmIIIIIINuCl....
            ....NNI?m?IIIIIINN...... ..JNBNIIIIIIIIIINBNJ.... ..JNBNIIIIIIIInT..l5.... ....NNIIIIIII2SSSSSS2...
            ..lCuNIIIIII*GGGGGGGG*.. ..+BBNIIIII2GLRRRRRRLG2. ..lC+u3IIInSGRAAAAAARGS. ....CBuNNNlSGYLLLLLLYGS.
            .....C+BuN.SGYL@@LLLYGS. ......CBC..SGRALLAAARGS. ......l+l..SGRALLAAARGS. ...........SGRALLAAARGS.
            ...........2GLRYYRRRLG2. ............*GGGGGGGG*.. .............2SSSSSS2... ........................
        }
        allpins,16 {
            ......///////... .....gFFFFFFFk.. ...kvFgjgijjVF.. ../gFFFQFQtjiF..
            .-FvQQQQQgvjiF.. kFFjVjjjjiFF%F.. -qFjFVjjjiviiF.. qvFjjjjjt22225..
            qvFjjjjt@@YYY@7. -qFjjjj2@AAAA_Y. kFFjjjj2GYYYY@Y. .-FvQQq2YsY_sRY.
            ../ggvg2YAYsA_Y. ...kk/g2@_@R_~Y. ........7YYYYYS. ................
        }
        allpins,24 {
            ........................ ........qvggggggggvq.... .......qFFggggggggFFq... .....kkvFgtjQQjjjjtFv...
            .....gggFFVjggjjjjjgg... ...-QFFFFFggFFQtjjjgg... ...gFgggggggggFgjjjgg... .qkF%jjjjjjjjj%F%Vjgg...
            qFFFVj%%jjjjjjVFFFVgg... .qQFVjFFjjjjjjVFQVjgg... ..qFVj%%jjjjjj-/..nqv... /ggFVjjjjjjjj2SSSSSS2...
            /ggFVjjjjjjj*GGGGGGGG*.. ..qFVjjjjjj2GLRRRRRRLG2. .qQFVjjjjjnSGRAAAAAARGS. qFFFVjjjjjnSGYLLLLLLYGS.
            .qkF%jjjjj.SGYL@@LLLYGS. ...gFggggg.SGRALLAAARGS. ...-QFFggF/SGRALLAAARGS. .....gg.qFqSGRALLAAARGS.
            .....kk./g/2GLRYYRRRLG2. ............*GGGGGGGG*.. .............2SSSSSS2... ........................
        }
        title,16 {
            ................ ................ .PJJJJJJJJJJJJP. lB:mmmmmmmmmm:Bl
            PBAAAAAAAAAAAABP PBAp:::::rAAAABP PBAAsssssAAAAABP PBAXmpAAAAAAAABP
            PBAso?AhDDDDDDdP PBAAAAADhwzZZZDe PBAAAAADZ^zIIIDe PBAAAAADZ^zIIIDe
            lB:mmmmD66DKKKDe .PJJJJJmKKKKKK!. ................ ................
        }
        title,24 {
            ........................ ........................ ........................ ...5CCCCCCCCCCCCCCCC5...
            .lNBBBBBBBBBBBBBBBBBBNl. .:BpXXXXXXXXXXXXXXXXpB:. .NNAAAAAAAAAAAAAAAAAANN. .NNAAsHHHHHHHsAAAAAAANN.
            .NNAA++++++++mAAAAAAANN. .NNAAsHHHHHHHsAAAAAAANN. .NNAAAssAAAAAAAAAAAAANN. .NNAAb++xAAAAAAAAAAAANN.
            .NNAAoffHAAwWWWWWWWWWdN. .NNAAAAAAA3DzzzDzzzzzDz. .NNAAAAAAAZDwIZDZIIIIzz. .NNAAAAAAAZDwIZDZIIIIzz.
            .NNAAAAAAAZDwIZDZIIIIzz. .NNAAAAAAAZDwIZDZIIIIzz. .:BpXXXXXXxDKw4D4wwwwzW. .lNBBBBBBBBDDDDDDDDDDDM.
            ...5CCCCCCCCMMMMMMMMMe.. ........................ ........................ ........................
        }
        page,16 {
            ................ ..P+BBBBBBB:T... ..+:HHHHHHoNU... ..BHAAAAAAAmJ...
            ..BHs::::xAmJ... ..BHAXXXXHAmJ... ..BHAHHsAAAUJ... ..BHsNN:AneMe...
            ..BHAAAA-zDDD6T. ..BHAAAnzDDDWh!. ..BHAAAeD6DWjZD. ..BHAAAMzAwI^DDT
            ..uXAAAeD6A3zDW. ..UuNNN96DWzDDM. ...PCCCCT!DDWM.. ...........T....
        }
        page,24 {
            ........................ .....PCCCCCCCCCCP....... ...TbBBBBBBBBBBBBbT..... ...UBmXXXXXXXXXXmBU.....
            ...+NAAAAAAAAAAAAN+..... ...NNAAAAAAAAAAAANN..... ...NNAAoppppppoAANN..... ...NNAAbBBBBBBbAANN.....
            ...NNAAAssssssAAANN..... ...NNAAAAAAAAAAAANN..... ...NNAAxNNNxAAAnn59..... ...NNAAxNNNxAnTMKKMT....
            ...NNAAAAAAAnMzDDDDzM... ...NNAAAAAAnMDDDDDDDDM.. ...NNAAAAAATzDDDDDz3wzT. ...NNAAAAAnMDDDDDz3AZDM.
            ...NNAAAAAnKDh3WD^A3DDK. ...NNAAAAAnKDhAj^A3zDDK. ...NNAAAAAnMDDwAAIzDDDM. ...JBfsssssTzDDw3zDDDzT.
            ...lNBBBBBB5MDDDDDDDDM.. ....T9UUUUU9.MzDDDDzM... ..............TMKKMT.... ........................
        }
        allpages,16 {
            .....-//////-... ....qFFFFFFFFq.. ..T/gQiiiitj%g.. ./FFFFFFFFF%iF..
            .QvAAAAAAAVFiF.. .QQAAAAAAAtFiF.. .QQAvFFFFjtgiF.. .QQAAjjjjn/q/k..
            .QQAVQ%j-gFFFvT. .QQAVQ%TgFFFg%k. .QQAAAA/FvFgjiF. .QQAAAAqgAijiFFT
            .QQAAAA/FvAtFFg. ./FggggqvFgFFFq. ../qqqqqTkFFgq.. ...........T....
        }
        allpages,24 {
            ........................ ......./vgggggggggv/.... ....../FFgggggggggFF/... ......vFtjjjjjjjjjtFv...
            .../vgFFgggggggvijjgg... ../FFggggggggggFFijgg... ..vFjAAAAAAAAAAjFvjgg... ..ggAAAAAAAAAAAAggjgg...
            ..ggAAAAAAAAAAAAggjgg... ..ggAAvFFFFFFvAAggjgg... ..ggAAiQQQQQQiAnqqnvg... ..ggAAAAAAAAAnTqkkqT/...
            ..ggAAjiiijAnqFFFFFFq... ..ggAAvFFFvnqFFFFFFFFq.. ..ggAAjiiitTFFFFFFgtVFT. ..ggAAAAAAnqFFFFFFtAiFq.
            ..ggAAAAAAnkF%jgFtAtFFk. ..ggAAAAAAnkFVAjtAtFFFk. ..ggAAAAAAnqFFVAAjgFFFq. ..QFVjjjjjjTFFFVjgFFFFT.
            ..-gFFFFFFFqqFFFFFFFFq.. ...Tqkkkkkkk.qFFFFFFq... ..............TqkkqT.... ........................
        }
        numbers,16 {
            ................ ..lNBBBBBBBBNl.. ..+:HHHHHHHH:+.. ..BHAAAAAAAAHB..
            ..BHAA^4A4ZAHB.. ..BHAAhKAWZAHB.. ..BH^WzzWDz^HB.. ..BHA3zhwD3AHB..
            ..BHA3Dwhz3AHB.. ..BH^zDWzzW^HB.. ..BHAZWAKhAAHB.. ..BHAZ4A4^AAHB..
            ..BHAAAAAAAAHB.. ..+:HHHHHHHH:+.. ..lNBBBBBBBBNl.. ................
        }
        numbers,24 {
            ........................ .....P9UUUUUUUUUU9P..... ....bBBBBBBBBBBBBBBb.... ...UBmHHHHHHHHHHHHmBU...
            ...+uAAAAAAAAAAAAAAu+... ...NNAAAAAAAAAAAAAANN... ...NNAAAAA6wAA6wAAANN... ...NNAAAA3D4A3D4AAANN...
            ...NNAAAAZDwAZDwAAANN... ...NNAA6WzDzWzDz6AANN... ...NNAA6WDDzWDDz6AANN... ...NNAAAAWDAAWDAAAANN...
            ...NNAAAADWAADWAAAANN... ...NNAA6zDDWzDDW6AANN... ...NNAA6zDzWzDzW6AANN... ...NNAAAwDZAwDZAAAANN...
            ...NNAAA4D3A4D3AAAANN... ...NNAAAw6AAw6AAAAANN... ...NNAAAAAAAAAAAAAANN... ...+uAAAAAAAAAAAAAAu+...
            ...UBmHHHHHHHHHHHHmBU... ....bBBBBBBBBBBBBBBb.... .....P9UUUUUUUUUU9P..... ........................
        }
        accumulate,16 {
            .....-PPP....... ....PuNNNN...... ..CuBxIIINB+l... .lBppNxxxuo:+...
            .PBAAXpppHAHB... .PBAAAAAAAAHB... .PBAsHHHHAAHB... .PBAo:::J-2S2...
            .PBAAAAAlYGGGLT. .PBAX::-YG*sGGc. .PBArHH2G*8ALY@. .PBAAAASGsAAA~GT
            .PBAAAAlGGLAGGY. .Tubmmm5LGY~GGS. ..lJJJJJ-c@GYS.. ...........T....
        }
        accumulate,24 {
            ........................ .......P:bbbb:P......... ......-uubbbbuu-........ ....U+uBfIIIIfBu+U......
            ...:BuNBfIIIIfBNuB:..... ..lBmAsuubbbbuusAmBl.... ..CBXAAH::::::HAAXBC.... ..CBXAAAAAAAAAAAAXBC....
            ..CBXAAAAAAAAAAAAXBC.... ..CBXAAAAAAAAAAAAXBC.... ..CBXA?b+++++xAnn-UP.... ..CBXAsmmmmmmPTSccST....
            ..CBXAAAAAAAnS@GGGG@S... ..CBXAAHoosnSGGG77GGGS.. ..CBXAH+++JT@GGGssGGG@T. ..CBXAAHoo-SGGGGssGGGGS.
            ..CBXAAAAAncG7ssAAss7Gc. ..CBXAAAAAncG7ssAAss7Gc. ..CBXAAAAAnSGGGGssGGGGS. ..lBmAAAAAAT@GGGssGGG@T.
            ...:BuNNNNN5SGGG77GGGS.. ....U+NNNNN+-S@GGGG@S... ..............TSccST.... ........................
        }
        fix,16 {
            ................ ................ .NBBBBBB:....... .B9PPPP5u:......
            .BPlJ5..lu:..... .BPJmu...lNPK-.. .BP5uJ....T6Dz-. .BP......T6z-Kz-
            .B5.....T6WWKKz- .:ul...T6W--Dz-. ..:ul.T6W-.Kz-.. ...:ul!z-.Kz-...
            ....:+6K.Kz-.... .....TzzDDe..... ......!!MT...... ................
        }
        fix,24 {
            ........................ ........................ ........................ .lNNNNNNNNNNJ...........
            .CBuNNNNNNNuB:.......... .CBC........:B:......... .CBC..CC.....:B:........ .CBC.:BB:.....:BJ.......
            .CBC.uxxu......JJ-WK.... .CBC.:BB:.......-WDDK... .CBC..CC.......-WD!KDK.. .CBC..........-WD6..KDK.
            .CBC.........-WDWDK.KDK. .5B:........-WD!.KDWDK.. ..:B:......-WD!...zDK... ...:B:....-WD!...KDK....
            ....:B:...WD!...KDK..... .....:B:.eDK...KD6...... ......:BUMDM..KD6T...... .......UPKDeMKD6T.......
            .........6DDDD6T........ .........K6KMe.......... ........................ ........................
        }
        replace,16 {
            .....-PPP....... ....PuNNNN...... ..CuBxIIINB+l... .lBppNxxxuo:+...
            .PBAAXpppHAHB... .PBAAAAAAAAHB... .PBAsHHHHAAHB... .PBAo:::J-eMe...
            .PBAAAAA-zDDD6T. .PBAX::-zDz^WD!. .PBArHHMD66IjWD. .PBAAAAMWIIjAZDT
            .PBAAAAeDDzIZzW. .Tubmmm56DD4DDM. ..lJJJJJ-!DDWM.. ...........T....
        }
        replace,24 {
            ........................ .......P:bbbb:P......... ......-uubbbbuu-........ ....U+uBfIIIIfBu+U......
            ...:BuNBfIIIIfBNuB:..... ..lBmAsuubbbbuusAmBl.... ..CBXAAH::::::HAAXBC.... ..CBXAAAAAAAAAAAAXBC....
            ..CBXAAAAAAAAAAAAXBC.... ..CBXAAAAAAAAAAAAXBC.... ..CBXA?b+++++xAnn-UP.... ..CBXAsmmmmmmPTMKKMT....
            ..CBXAAAAAAAnMzDDDDzM... ..CBXAAHoosnMDDDDzDDDM.. ..CBXAH+++JTzDDDwAKDDzT. ..CBXAAHoo-MDDDD6AA4DDM.
            ..CBXAAAAAnKDZIIIAAA4DK. ..CBXAAAAAnKDZIIIAAA4DK. ..CBXAAAAAnMDDDD6AA4DDM. ..lBmAAAAAATzDDDwAKDDzT.
            ...:BuNNNNN5MDDDDzDDDM.. ....U+NNNNN+-MzDDDDzM... ..............TMKKMT.... ........................
        }
        navigate,16 {
            ................ .9NNNP....:NN:.. .NmfN:PPP9BffBP. .NfIbBBBBBBIIBP.
            .NNbuU...lBbbBl. .P:BUT.TMMxJJC.. ..PB..ezDzDK.... ..PB.Tz63IwDM...
            ..PB.MD3III46... ..9BlMzIIII4W... .:BBBxDwII3zK... .NfIbJKD44zDK...
            .NfIbJ.M6WKKDK.. .:BBBC......KDK. ..PPl........KDT ..............T.
        }
        navigate,24 {
            ........................ ...PPPP.........PPPP.... ..bBBBBb.......bBBBBb... .PBbxxbBP.....PBbxxbBP..
            .PBxIIxBuNNNNNuBxIIxBP.. .PBxIIxBuNNNNNuBxIIxBP.. .PBbxxbBP.....PBbxxbBP.. ..bBBBBb.......bBBBBb...
            ...PuuP....-!KKMPPPP.... ....NN....!DDDDDze...... ....NN...!DDKwhWDDe..... ....NN..-DDZIIIIKD6.....
            ....NN..!DKIIIII3DDT.... ....NN..KDwIIIIII6De.... ...PuuP.KDhIIIIIIWDe.... ..bBBBBbMDWIIIII^DD.....
            .PBbxxbBPzDK3II^zDK..... .PBxIIxBPeDDD6WDDDDe.... .PBxIIxBP.e6DDDDKDDDe... .PBbxxbBP...Tee..eDDDe..
            ..bBBBBb..........eDDDe. ...PPPP............eDDK. ....................eKe. ........................
        }
        locate,16 {
            .......ee....... .......KK....... .....CbddbC..... ...-bBmWWmBb-...
            ...bN?IwwI?Nb... ..CB?IIZZII?BC.. ..bmII6DD6IImb.. eKdWwZD33DZwWdKe
            eKdWwZD33DZwWdKe ..bmII6DD6IImb.. ..CB?IIZZII?BC.. ...bN?IwwI?Nb...
            ...-bBmWWmBb-... .....CbddbC..... .......KK....... .......ee.......
        }
        locate,24 {
            ...........TT........... ...........66........... ...........zz........... ........lUbDDbUl........
            ......-:BBuDDuBB:-...... .....luB:oIzzIo:Bul..... ....-uBfIII44IIIfBu-.... ....:BfIIIIIIIIIIfB:....
            ...lB:IIII^hh^IIII:Bl... ...UBoIIIhDDDDhIIIoBU... ...buIII^DD44DD^IIIub... T6zDDz4IhD4AA4DhI4zDDz6T
            T6zDDz4IhD4AA4DhI4zDDz6T ...buIII^DD44DD^IIIub... ...UBoIIIhDDDDhIIIoBU... ...lB:IIII^hh^IIII:Bl...
            ....:BfIIIIIIIIIIfB:.... ....-uBfIII44IIIfBu-.... .....luB:oIzzIo:Bul..... ......-:BBuDDuBB:-......
            ........lUbDDbUl........ ...........zz........... ...........66........... ...........TT...........
        }
        similar,16 {
            ................ .T9UUUUUU9T..... .bubbbbbbub..... .BoIIIIIIoB.....
            .BoIII333ou--T.. .BoII%FFFFFFFFq. .BoIIF%tttttt%F. .BoIIFijjjjjjiF.
            .BoIIFi%FFFF%iF. .Bp??FitiiiitiF. .UBBBFiVQQQQViF. ..-llFiVQQQQViF.
            .....FijjjjjjiF. .....vgvvvvvvgv. .....TkQQQQQQkT. ................
        }
        similar,24 {
            ........................ ........................ ..T9JJJJJJJJJJ9T........ ..+BBBBBBBBBBBB+........
            .5BxIIIIIIIIIIxB5....... .UBoIIIIIIIIIIoBU....... .UBoIIIIIIIIIIoBU....... .UBoIIIIIV%%%%Q0=kkkq...
            .UBoIIIIvFFFFFFFFFFFFv.. .UBoIIIiFQttttttttttQF/. .UBoIII%FijjjjjjjjjjiFk. .UBoIII%FijjjjjjjjjjiFk.
            .UBoIII%FijQggggggQjiFk. .UBoIII%FijQggggggQjiFk. .5BxIII%FijjjjjjjjjjiFk. ..+BBBB0FijtVVVVVVtjiFk.
            ..T9JJJ=FijgFFFFFFgjiFk. .......kFijtVVVVVVtjiFk. .......kFijjjjjjjjjjiFk. .......qF%jjjjjjjjjj%Fq.
            .......TgFFFFFFFFFFFFgT. ........-kvvvvvvvvvvk-.. ........................ ........................
        }
        settings,16 {
            ................ ......UBBU...... ...9:P+99+P:9... ..9u:BJ--JB:u9..
            ..::........::.. ..PB..!WW!..BP.. .U+J.!DhhD!.J+U. .B9-.WhIIhW.-9B.
            .B9-.WhIIhW.-9B. .U+J.!DhhD!.J+U. ..PB..!WW!..BP.. ..::........::..
            ..9u:BJ--JB:u9.. ...9:P+99+P:9... ......UBBU...... ................
        }
        settings,24 {
            ........................ .........T9UU9T......... .........CBBBBC......... .....5J-.JBllBJ.-J5.....
            ....5BBu+BN..NB+uBB5.... ...5BN5NuUl..lUuN5NB5... ...JB5..T......T..5BJ... ...-uN.....ee.....Nu-...
            ....+uT..MzDDzM..Tu+.... .TCJBU..MDz44zDM..UBJCT. .9BBNl..zz3II3zz..lNBB9. .UBl...eD4IIII4De...lBU.
            .UBl...eD4IIII4De...lBU. .9BBNl..zz3II3zz..lNBB9. .TCJBU..MDz44zDM..UBJCT. ....+uT..MzDDzM..Tu+....
            ...-uN.....ee.....Nu-... ...JB5..T......T..5BJ... ...5BN5NuUl..lUuN5NB5... ....5BBu+BN..NB+uBB5....
            .....5J-.JBllBJ.-J5..... .........CBBBBC......... .........T9UU9T......... ........................
        }
        inspect,16 {
            ................ ..5l.......PP... .bBu5PPPPPUBB9.. .BBBBBBBBBBBBJ..
            .9Bb......PuuP.. ..BP.......JJ... ..BP.......552c. ..BP........2@G2
            ..BP.......2@GS. ..BP2cT...2@GS.. .PBUcG*T.2@GS... .uBBP*G*2@GS....
            .uBBPT*GGGS..... .PJ9..T*GS...... ........2....... ................
        }
        inspect,24 {
            ........................ ........................ ..-99-..........-99-.... .-uBBu-........-uBBu-...
            .9BBBBuNNNNNNNNuBBBB9... .9BBBBuNNNNNNNNuBBBB9... .-uBBu-........-uBBu-... ..-uu-..........-uu-....
            ...NN............NN..... ...NN............JJ.-S-. ...NN..............-YG*. ...NN.............-YGG*.
            ...NN............-YGGY-. ...NN...........-YGGY-.. ...NN.-**-.....-YGGY-... ..-uu-SGGY-...-YGGY-....
            .-uBBulYGGY-.-YGGY-..... .9BBBB9-YGGYlYGGY-...... .9BBBB9.-YGGGGGY-....... .-uBBu-..-YGGGY-........
            ..-99-....-YGY-......... ...........-S-.......... ........................ ........................
        }
        refmap,16 {
            ................ ..PPPPPPPPPPPP.. .UBBBBBBBBBBBBU. .BfIIIIII^IIIfB.
            .BoIIIIIIW6IIoB. .BoZKKKKK6DKIoB. .BoZKKKKKKKhIoB. .BoIIIIIIIIIIoB.
            .BoIIIIIIIIIIoB. .BoI%QQQQQQQioB. .BoIQFvQQQQQioB. .BoIIQvIIIIIIoB.
            .BfIII?IIIIIIfB. .UBBBBBBBBBBBBU. ..PPPPPPPPPPPP.. ................
        }
        refmap,24 {
            ........................ ........................ ...lCCCCCCCCCCCCCCCCl... ..9BBBBBBBBBBBBBBBBBB9..
            .lB+ffffffffffffffff+Bl. .CBfIIIIIIIIIIwIIIIIfBC. .CBfIIIIIIIIIwD6IIIIfBC. .CBfIIIIIIIIII6D6IIIfBC.
            .CBfI4zzzzzzzzzDDKIIfBC. .CBfI4zzzzzzzzzzz4IIfBC. .CBfIIIIIIIIIIIIIIIIfBC. .CBfIIIIIIIIIIIIIIIIfBC.
            .CBfIIIIIIIIIIIIIIIIfBC. .CBfIIIIIIIIIIIIIIIIfBC. .CBfIIQgggggggggggQIfBC. .CBfIIQFFgggggggggQIfBC.
            .CBfIIIQFQIIIIIIIIIIfBC. .CBfIIIIQFVIIIIIIIIIfBC. .CBfIIIIIVIIIIIIIIIIfBC. .lB+ffffffffffffffff+Bl.
            ..9BBBBBBBBBBBBBBBBBB9.. ...lCCCCCCCCCCCCCCCCl... ........................ ........................
        }
        bom,16 {
            ................ .TJbbbbbbbbJT... .UNppppppppNU... .JmAAAAAAAAmJ...
            .J:HHHHHHHH:J... .JBBBBBBBBBBJ... .JmAHNAAAAAmJlY2 .JmAHNAAAAAm:YGS
            .JmAHNAAAAAmGG8. .JmAHNsG8AA*Gc.. .JmAHNsYG87G*... .JmAHNAsYGGGJ...
            .JmAHNAAsYY:J... .UNpmupppppNU... .TJbbbbbbbbJT... ................
        }
        bom,24 {
            ........................ ........................ ..T:BBBBBBBBBBBBB:T..... ..JB:mmmmmmmmmmm:BJ.....
            ..NNAAAAAAAAAAAAANN..... ..NNAAAAAAAAAAAAANN..... ..NNAAAAAAAAAAAAANN..... ..NBNNNNNNNNNNNNNBN.....
            ..NBNNNBBNNNNNNNNBN..... ..NNAAANNAAAAAAAANN.T77T ..NNAAANNAAAAAAAANN.*GG2 ..NNAAANNAAAAAAAANN7GGYT
            ..NNAAANNAAAAAAAANyGGY-. ..NNAAANNA_8sAAAA,GG@l.. ..NNAAANNAYG@sAARGG@2... ..NNAAANNAcGG@s_GGG2....
            ..NNAAANNAA7GG@@GG,..... ..NNAAANNAAA7GGGGyN..... ..NNAAANNAAAA7GG8NN..... ..NNAAANNAAAAA~~ANN.....
            ..JB:mmuummmmmmm:BJ..... ..T:BBBBBBBBBBBBB:T..... ........................ ........................
        }
    }
}
# END VECTOR ASSETS

# In Tk 8.4 a new blank photo is transparent. Populate only contiguous runs
# of artwork so the hover and checked button backgrounds remain visible.
proc ::QuickToolbarIcons::Photo {name id size} {
    variable Keys; variable PhotoPalette; variable Pixels
    if {$name eq "" || [lsearch -exact $Keys $id] < 0 ||
        ($size ne "16" && $size ne "24")} {
        error "Invalid toolbar photo name, action or size"
    }
    if {[lsearch -exact [image names] $name] >= 0} {
        if {[image type $name] ne "photo"} {error "Not a photo: $name"}
        $name configure -width $size -height $size
        $name blank
    } else {
        image create photo $name -width $size -height $size
    }
    array set colors $PhotoPalette
    set y 0
    foreach row $Pixels($id,$size) {
        foreach positions [regexp -all -inline -indices {[^.]+} $row] {
            foreach {left right} $positions break
            set run {}
            foreach ch [split [string range $row $left $right] ""] {
                lappend run "#$colors($ch)"
            }
            $name put [list $run] -to $left $y
        }
        incr y
    }
    return $name
}

proc ::QuickToolbarIcons::Path {directory key size} {
    variable Keys
    if {$directory eq "" || [lsearch -exact $Keys $key] < 0 ||
        ($size ne "16" && $size ne "24")} {
        error "Invalid toolbar icon path or size"
    }
    return [file join $directory "$key$size.bmp"]
}

proc ::QuickToolbarIcons::Bitmap {key size} {
    variable Palette; variable Pixels
    # Both widths give DWORD-aligned 24-bit scan lines. BI_RGB stores
    # bottom-to-top in BGR order, using a 14 + 40 byte header.
    set rows {}
    foreach row $Pixels($key,$size) {set rows "$row$rows"}
    set body [binary format H* [string map $Palette $rows]]
    set bytes [expr {$size * $size * 3}]
    if {[string length $body] != $bytes} {error "Invalid icon $key ($size)"}
    set result [binary format a2iiiiiissiiiiii BM [expr {54+$bytes}] 0 54 40 $size $size 1 24 0 $bytes 0 0 0 0]
    append result $body
    return $result
}

proc ::QuickToolbarIcons::Matches {path data} {
    if {![file exists $path]} {return 0}
    if {[file type $path] ne "file"} {error "Not a regular toolbar icon file: $path"}
    if {[file size $path] != [string length $data]} {return 0}
    set f [open $path r]
    set failed [catch {
        fconfigure $f -translation binary
        set contents [read $f [string length $data]]
    } message]
    close $f
    if {$failed} {error $message}
    return [expr {$contents eq $data}]
}

proc ::QuickToolbarIcons::Ensure {directory} {
    variable Keys
    if {$directory eq ""} {error "Missing toolbar icon cache directory"}
    file mkdir $directory
    foreach key $Keys {
        foreach size {16 24} {
            set path [Path $directory $key $size]
            set data [Bitmap $key $size]
            if {[Matches $path $data]} {continue}
            # Multiple Capture processes may start together. Only publish
            # complete files, and accept an identical file from another writer.
            set staging "$path.[pid]-[clock clicks].tmp"
            set f [open $staging {WRONLY CREAT EXCL}]
            if {[catch {
                fconfigure $f -translation binary
                puts -nonewline $f $data
                close $f; set f ""
                file rename -force -- $staging $path
            } message]} {
                if {$f ne ""} {catch {close $f}}
                catch {file delete -- $staging}
                if {![Matches $path $data]} {error $message}
            }
        }
    }
    return $directory
}
