package opencj::multipart

// main(): Int64 {
//     let boundaryString = "--------------------------761903867315179375835300"
//     try (f = File("./testdata/formData", OpenMode.Read)) {
//         try (reader = MulitpartReader(f, boundaryString.toArray(), 100)) {
//             let form = reader.form
//             for ((k, v) in form.values) {
//                 println("${k}=${v}")
//             }
//             for ((k, v) in form.files) {
//                 for (f in v) {
//                     println("${k}=${f.filename} ${f.size}")
//                     try (r = f.open()) {
//                         let buf = Array<Byte>(10, {_ => 0})
//                         let l = r.read(buf)
//                         println("readCount=${l} buf=${buf}")
//                     }
//                 }
//             }
//         }
//     }
//     return 0
// }
