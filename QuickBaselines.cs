using System;
using System.IO;
using System.Reflection;

// Only public data ships. The installed helper is copied byte-for-byte into
// the worker, so its assembly metadata identifies the original base script
// even when Capture has a local, profile-rendered Tcl file.
internal static class QuickBaselines
{
    internal const string PublicKey = "<RSAKeyValue><Modulus>usXgUTpoK4WbxI8KEWWlwI2+4MiCaqQQquZUJYyjrEdcIjinm1zEQtzIaBziJlYcfcHtBtbvZQ+k6YcUK4R/oQsB9RGU4/NV+I25EHYggAoXWYfm5GpFl/wRyaeJVgYToyMyU3Uai7e2dEqnFNqr6z5jREtu0MfzS5N38RGP/0m2BLiQ6OisSTfwdNEvykP550OqnNyqhxD6UnF1C9fUE8wP3nZ+mm42CpwXoYMEkCju0qEMTge/yRmJ18caYjVIOMuPY9UdrU8HRBLbqDhMQUE/jqvzFL00pjWIszv8wpEYmBTGngqAO+/gf8uh92ZnRpY/uim2P2cPoU/Ry1TpZctQX8CxbhY/e9ZMDXLUVv3pdHeN4NYG1jqd5KvskVkv9accgZiV82C9VWFo4b7SN/LTWK4/Ahx99AvFbgZVtpSsWfkbQGwooyFrcWUCeezJJPkqJZNOhW6gYwoYkUV/RnvW1cgs7lWXXIm0f7UBpDeq2Au3bI249bkGdrlQdAH9</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>";

    internal static bool Known(string version, string baseTclSha256, string exeSha256)
    {
        var assembly = typeof(QuickBaselines).Assembly;
        if (assembly.GetName().Version.ToString(3) == version) {
            var stamp = (AssemblyDescriptionAttribute)Attribute.GetCustomAttribute(assembly, typeof(AssemblyDescriptionAttribute));
            return stamp != null && String.Equals(stamp.Description, "OQT1:" + baseTclSha256, StringComparison.OrdinalIgnoreCase)
                && String.Equals(exeSha256, QuickUpdate.Digest(File.ReadAllBytes(assembly.Location)), StringComparison.OrdinalIgnoreCase);
        }
        // Historical public bases for an optional second installation.
        switch (version) {
            case "0.44.0":
                return Match(baseTclSha256, exeSha256, "e726098b40e86648fce620e07e4f7393bff2bd349e13dccb458aaf9d46bf8b20",
                    "57a05c88e0ab401acfa6dda3fc0fa9e141b032b50cda8072cfc427d1ef3a59d5");
            case "0.43.0":
                return Match(baseTclSha256, exeSha256, "3fef3bdcfbe8c850e260553967c61557bf904dcf574f2ca17c20b4d85fab2d5c",
                        "71ae0636bc55304108efaf0f39f90cdd7f7f8ac32dc2033dcd0e878a6cc1f7d8")
                    || Match(baseTclSha256, exeSha256, "f8d9cb08067a8e11d2ebff39a8c7d5cc28a7f1cc251add8402753bb09251ea28",
                        "ed834e4d9ea924436ad065dbb68ec2b08df0ad416c8e34ad0ef20f380a0658a7");
            case "0.42.0":
                return Match(baseTclSha256, exeSha256, "42ee4883d52e3dd833f80e5a2639a732086abac40505ae9b2f469cbaea385cd5",
                    "2c46a7cb2526f0e9c935e72c544254e3c39a056f1391f4f168c065513d06ad30");
            case "0.41.0":
                return Match(baseTclSha256, exeSha256, "9cd65db89d9b73c2095ee749d16ea14c58b45cf0602104560ad3c2dd457745c2",
                    "5edf801d430e8c364f8b46562affbb02a052de77449cb575c5f5a53deff5d356");
            case "0.40.10":
                return Match(baseTclSha256, exeSha256, "4f3aa80328f4773b9f449debdce8d83f035915990db89e962b4134d54abd4d1b",
                    "f49829ddf4cdc44ce534878db56f5d88b2365e9c50e57c6dce3eb6324e4ad768");
            case "0.40.9":
                return Match(baseTclSha256, exeSha256, "96c197017278983648489b22ee7196865fd0855e31e80f1a52ac0ee8efb433a7",
                    "cb16f896adb770f6b24c4ae70ef2c342884d2010fc26c924e958489c1bd9c901");
            case "0.40.8":
                return Match(baseTclSha256, exeSha256, "218b0e886a7f547f7a895e12b19a363208020618b96942c2675db124fdb3e525",
                    "ea0c9e41cafdadd6c9f5b131afa8042b9a55233f80d38637f75d760833462601");
            case "0.40.7":
                return Match(baseTclSha256, exeSha256, "40909c50bbf2655b7a7a4fdfdc415dc1a823be090961665d9988a0f651a53290",
                    "5961f6f6969aca2484cdb008f4ad6d1efdd3393651b533f7376581c746db233d");
            case "0.40.6":
                return Match(baseTclSha256, exeSha256, "ca18b2f7bebedd59d0176f71ec7b9d719e4031550d1f02681a4ded0b2c0d9d76",
                    "9e25e2143cde3490c00005ecb1b6488c56d45e58427f4a6ebca0ff4ab3339435");
            case "0.40.5":
                return Match(baseTclSha256, exeSha256, "4ef99024ac18e5d87fee0f61504d0376623b34c9da785d797af4e317725d1632",
                    "38bf7f388aeecf4ce4ca632ad7a349e14110c6f2bffa718b5a5e9d75a4a8b5c3");
            case "0.40.4":
                return Match(baseTclSha256, exeSha256, "3e8437b548055078c64585b619307f91aa976cb3d8eda0152150b02ecb2cb823",
                    "2c1976105cfb833cad79a2fa62bebd9b1bbd235d878f42878a6f9d4d919482e4");
            case "0.40.3":
                return Match(baseTclSha256, exeSha256, "fa3ec5c211987d95fd8dfbef3013e4d20a4aeea72c1ce9a231dafcef20a1a326",
                    "59246bb184fd87ba024869651aa07d34afc2bcdf1feeda00eb375c7e3fcd4df2");
            case "0.40.2":
                return Match(baseTclSha256, exeSha256, "68895380606bb17211511bd4d50650bf051b2ab922a2d7b77f160bfb987208ab",
                    "2ade71cb9ff74b2ff88b6b3db2c79f9819626f4a0b03e16b759f553713bbe4c9");
            case "0.40.1":
                return Match(baseTclSha256, exeSha256, "cf8ba4d60c1bc73f616716e47f2d2df85198778a5513aa2d19ba458b012333cf",
                    "09caac9696ee73e9a475e2745629334c845cc87dd614d2b33df2798cffa741f0");
            case "0.40.0":
                return Match(baseTclSha256, exeSha256, "c39593f0c5d1e64e90041d87fdc861f08e34d300468744f75461821e86ebff40",
                    "dcf88fe24f4321f6cca523df36644320f63507576a502cca9912370ea92ae0a5");
            case "0.38.0":
                return Match(baseTclSha256, exeSha256, "da0f8e78d9c73e7c668bdb376b9737127d5c08036ad0e225789e5c4ad61b0f8f",
                    "993b74e07a0d571231ccb641008bbb2e425cd9202a7dda0d8d81b30b056d17b5");
            case "0.37.0":
                return Match(baseTclSha256, exeSha256, "f2539cc8f283233d2057b112ba9e4e3b0bc06a6626ee01e3d551e3a43c57af26",
                    "e416e9ae29ded9e289883dac60ec5a609b0dfe97d52e97ad2615e8b39a65be38");
            case "0.36.0":
                return Match(baseTclSha256, exeSha256, "3fa2d6e0fe3eeba17a8ce065fcf5271e950a19e0afd472394cd9597ee423669a",
                    "542385728b119551487f0e3b84610ce15070271a823f062b0a5d282cc1a44f5e");
            case "0.35.0":
                return Match(baseTclSha256, exeSha256, "29a3cd58c32c25d7fd423e5d2e4bd187195bcdcb4f60fa2706ddfe903f1affb3",
                    "424b40f792f09b9b91208130a7791cd720c70d029119f3c15898e17c8f657457");
            case "0.34.0":
                return Match(baseTclSha256, exeSha256, "02000a68ae338c207966b9a2af8e25cd98f5ee76f1320f794a8675264294598d",
                    "bc7d172b9472365126fd5bd974c5882636e96cf0a1b67f2ba3cffc20d16a44d5");
            case "0.33.1":
                return Match(baseTclSha256, exeSha256, "0becdb519413728d86c0a35c00db2350e113c433945edcda89988bfd122a7571",
                    "a604a5f2ecff760d7ebb5e06d5e6c796ea928000c24ec809e5b47c2657ec2632");
            case "0.33.0":
                return Match(baseTclSha256, exeSha256, "129c3776be3f0ed6f94ab83d81342cdec728e6b3d2058d284e2333ae732bbd4f",
                    "f8f8dd6b7177e6855faf1298740d44ee994d712736d0ca2d271c3b4a4dc74557");
            case "0.32.0":
                return Match(baseTclSha256, exeSha256, "f6f9139bf0e7215c31d254a20407f4c27262b5df4b6bf245ddd129768926798b",
                    "f1697748e888e783fd3c95b4a8026205468275ac06fa1abed8eb092643f3b690");
            case "0.31.0":
                return Match(baseTclSha256, exeSha256, "0b316c6ef32178987297d059c36874c8b806e588eb140b7211035f8022e50131",
                    "1c213e5634722d3493ade15c1a0b2eb67a5457e6466a04c8d4b313ec34bf232c");
            case "0.26.7":
                return Match(baseTclSha256, exeSha256, "d1ad24b9a0192dc162035075d542b51e9da42c3affd0ca2d045ec0b50eff7085",
                    "611dea49769dbd322b47a90a91c2b9ca24085dec48d0c48d3a9a6ae2158ff8a2");
            default: return false;
        }
    }
    static bool Match(string tcl, string exe, string expectedTcl, string expectedExe)
    {
        return String.Equals(tcl, expectedTcl, StringComparison.OrdinalIgnoreCase)
            && String.Equals(exe, expectedExe, StringComparison.OrdinalIgnoreCase);
    }
}
