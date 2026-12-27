# On-screen keyboard: Chinese input in Firefox
plasma-keyboard 6.8.4 (KDE, GPL-2.0/3.0) with keep-the-composition.patch.

Problem: from the second word on, every letter typed with the Pinyin keyboard in Firefox was replaced by its first candidate at once (h a o gave 和啊哦). Firefox reports the text around the cursor after every letter; Qt's keyboard takes that for a moved cursor and finishes the word.
Fix: reports that only answer what the keyboard has just sent no longer count as a moved cursor.

Build: https://download.kde.org/stable/plasma/6.8.4/plasma-keyboard-6.8.4.tar.xz, `patch -p1 < keep-the-composition.patch`, `cmake -B build -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF && cmake --build build --target plasma-keyboard`, result build/bin/plasma-keyboard to /usr/local/lib/muyu-keyboard/.
/usr/local/bin/plasma-keyboard starts it, or the original if the libraries no longer fit. Back to the original: delete /usr/local/bin/plasma-keyboard and log in again.
