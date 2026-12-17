({
    login: function (component) {

        var email = component.get("v.email");
        var password = component.get("v.password");
        // Validate empty fields
        if (!email || !password) {
            this.showToast(
                "Error",
                "Please fill in all required fields.",
                "error"
            );
            return;
        }

        var action = component.get("c.doLogin");
        action.setParams({
            email: component.get("v.email"),
            password: component.get("v.password")
        });

        action.setCallback(this, function (response) {
            var state = response.getState();
            if (state === "SUCCESS") {
                var result = response.getReturnValue();
                component.set("v.message", result);
                if (result && result.startsWith("SUCCESS")) {

                    var arr = result.split(":");

                    // Save login
                    sessionStorage.setItem("chatLoggedIn", "true");
                    sessionStorage.setItem("chatUserId", arr[1]);
                    sessionStorage.setItem("chatUserName", arr[2]);

                    console.log(result);
                    console.log(arr);
                    console.log("--------", arr[2]);

                    // Clear input fields
                    component.set("v.email", "");
                    component.set("v.password", "");

                    component.set("v.showUserList", true);

                } else {
                    this.showToast(
                        "Error",
                        "Invalid Email or Password",
                        "error"
                    );
                }
            } else {
                console.log(response.getError());
            }
        });
        $A.enqueueAction(action);
    },

    showToast: function (title, message, type) {
        var toastEvent = $A.get("e.force:showToast");
        if (toastEvent) {
            toastEvent.setParams({
                title: title,
                message: message,
                type: type
            });
            toastEvent.fire();
        } else {
            alert(message);
        }
    },

    checkLogin: function (component) {

        var isLoggedIn = sessionStorage.getItem("chatLoggedIn");

        if (isLoggedIn === "true") {
            component.set("v.showUserList", true);
        } else {
            component.set("v.showUserList", false);
            component.set("v.showRegister", false);
        }
    },
    saveUser: function (component) {

        // 1) REQUIRED FIELDS FIRST
        var fullName = (component.get("v.regFullName") || "").trim();
        var username = (component.get("v.regUsername") || "").trim();
        var email = (component.get("v.regEmail") || "").trim();
        var phone = (component.get("v.regPhone") || "").trim();
        var password = component.get("v.regPassword") || "";
        var confirmPassword = component.get("v.regConfirmPassword") || "";

        if (!fullName || !username || !email || !phone || !password || !confirmPassword) {
            // show the red messages under the empty fields
            var fields = component.find("regField");
            if (fields) {
                [].concat(fields).forEach(function (input) {
                    input.showHelpMessageIfInvalid();
                });
            }
            this.showToast("Error", "Please fill in all required fields.", "error");
            return;
        }

        // 2) FIELD FORMAT VALIDATION (email, min length, phone etc.)
        var inputs = component.find("regField");
        var isValid = true;
        [].concat(inputs).forEach(function (input) {
            input.showHelpMessageIfInvalid();
            if (!input.get("v.validity").valid) {
                isValid = false;
            }
        });
        if (!isValid) {
            this.showToast("Error", "Please correct the highlighted fields.", "error");
            return;
        }

        // 3) PASSWORD RULES
        var passwordRegex = /^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[@$!%*?&]).{8,}$/;
        if (!passwordRegex.test(password)) {
            this.showToast(
                "Error",
                "Password must contain at least 8 characters, one uppercase letter, one lowercase letter, one number and one special character.",
                "error"
            );
            return;
        }

        // 4) CONFIRM PASSWORD
        if (password !== confirmPassword) {
            this.showToast("Error", "Password and Confirm Password do not match.", "error");
            return;
        }

        var action = component.get("c.registerUser");

        action.setParams({
            username: component.get("v.regUsername"),
            email: component.get("v.regEmail"),
            fullName: component.get("v.regFullName"),
            phone: component.get("v.regPhone"),
            password: component.get("v.regPassword")
        });

        action.setCallback(this, function (response) {

            var state = response.getState();
            if (state === "SUCCESS") {
                var result = response.getReturnValue();
                if (result && result.startsWith("SUCCESS")) {

                    var arr = result.split(":");

                    sessionStorage.setItem("chatLoggedIn", "true");
                    sessionStorage.setItem("chatUserId", arr[1]);
                    sessionStorage.setItem("chatUserName", arr[2]);

                    component.set("v.regUsername", "");
                    component.set("v.regEmail", "");
                    component.set("v.regFullName", "");
                    component.set("v.regPhone", "");
                    component.set("v.regPassword", "");
                    component.set("v.regConfirmPassword", "");

                    component.set("v.registerPasswordType", "password");
                    component.set("v.confirmPasswordType", "password");
                    component.set("v.registerEyeIcon", "utility:preview");
                    component.set("v.confirmEyeIcon", "utility:preview");

                    component.set("v.showRegister", false);
                    component.set("v.showUserList", true);
                }


                else if (result === "USER_EXISTS") {
                    this.showToast(
                        "Error",
                        "Username or Email already exists.",
                        "error"
                    );
                }
            } else {
                console.log(response.getError());
            }
        });
        $A.enqueueAction(action);
    },

})